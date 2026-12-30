import UIKit
import UniformTypeIdentifiers

/// Sends an audio file to the open chat as a voice note, the way WhatsApp sends its own recordings.
final class VoiceNoteSender: NSObject, UIDocumentPickerDelegate {
    static let shared = VoiceNoteSender()

    private static let send = Hook(
        feature: "voice", className: "WAMessageSender",
        selector: "sendMessageWithAudioFilePath:outgoingWaveform:draftMetrics:attachments:toChatSessions:mediaOrigin:"
            + "statusContentOriginInfo:statusDistributionInfo:statusCreativeToolsUsageInfo:duration:isViewOnce:backgroundColor:"
            + "openedFromURL:statusMentionsJIDs:statusMentionsChatSessions:isPremiumMessage:completion:",
        shape: "v136@0:8@16@24@32@40@48i56@60@68@76d84B92@96B104@108@116B124@?128")
    private static let waveform = Hook(feature: "voice", className: "WAPTTOutgoingWaveformData",
                                       selector: "initWithWaveformFilePath:waveform:", shape: "@32@0:8@16@24")
    private static let source = Hook(feature: "voice", className: "WAPTTRecordingMetrics", selector: "setSource:", shape: "v24@0:8Q16")
    private static let sender = Hook(feature: "voice", className: "WAContext", selector: "messageSender", shape: "@16@0:8")
    let available = [send, waveform, source, sender].allSatisfy(\.matches)

    private var chat: NSObject?

    func choose() {
        guard !CoverController.shared.covering else { return }
        let labels = LabelController.shared
        guard let screen = labels.openChat(), let chat = labels.get(screen, "chatSession") else {
            return labels.askForOneChat("The voice note goes to the open chat.")
        }
        self.chat = chat
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio])
        picker.delegate = self
        labels.present(picker)
    }

    func documentPicker(_ picker: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, let chat else { return }
        self.chat = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let open = url.startAccessingSecurityScopedResource()
            let result = Result { try VoiceNote(encoding: url, into: FileManager.default.temporaryDirectory) }
            if open { url.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async {
                switch result {
                case .success(let note): self.confirm(note, name: url.lastPathComponent, chat: chat)
                case .failure(let error):
                    log.error("voice note: could not convert")
                    let why = error as? VoiceNote.Problem == .empty ? "The file has no sound in it." : "Hush can't convert this audio file."
                    LabelController.shared.alert("Voice note not sent", why)
                }
            }
        }
    }

    private func confirm(_ note: VoiceNote, name: String, chat: NSObject) {
        let labels = LabelController.shared
        let discard = { _ = try? FileManager.default.removeItem(at: note.file) }
        // Hush may have locked while converting, and the question names the chat.
        guard !CoverController.shared.covering else { return discard() }
        guard let to = labels.get(chat, "displayName") as? String, !to.isEmpty else {
            discard()
            return labels.alert("Voice note not sent", "Hush couldn't tell which chat this is.")
        }
        let length = Int(note.seconds.rounded())
        let box = UIAlertController(title: "Send voice note to \(to)?",
                                    message: "\(name), \(length / 60):\(String(format: "%02d", length % 60))", preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in discard() })
        box.addAction(UIAlertAction(title: "Send", style: .default) { _ in
            // The shortcut for this button could still work behind the lock.
            CoverController.shared.covering ? discard() : self.send(note, to: chat)
        })
        labels.present(box)
    }

    private func send(_ note: VoiceNote, to chat: NSObject) {
        let labels = LabelController.shared
        let failed = { (why: String) in
            try? FileManager.default.removeItem(at: note.file)
            log.error("voice note: not sent")
            DispatchQueue.main.async { labels.alert("Voice note not sent", why) }
        }
        guard let context = labels.get(chat, "userContext"), let sender = labels.get(context, "messageSender"),
              sender.isKind(of: NSClassFromString(Self.send.className)!) else { return failed("Hush couldn't reach WhatsApp's sender.") }

        let bars = note.waveform.map { NSNumber(value: Double($0) / 100) } as NSArray
        typealias Alloc = @convention(c) (AnyClass, Selector) -> Unmanaged<NSObject>
        typealias Make = @convention(c) (Unmanaged<NSObject>, Selector, NSString, NSArray) -> Unmanaged<NSObject>
        let type: AnyClass = NSClassFromString(Self.waveform.className)!
        let alloc = NSSelectorFromString("alloc"), make = NSSelectorFromString(Self.waveform.selector)
        let empty = unsafeBitCast(method_getImplementation(class_getClassMethod(type, alloc)!), to: Alloc.self)(type, alloc)
        // The path is only a label here: WhatsApp reads the values from the list.
        let waveform = unsafeBitCast(class_getMethodImplementation(type, make)!, to: Make.self)(
            empty, make, note.file.path + ".waveform" as NSString, bars).takeRetainedValue()

        let metrics = (NSClassFromString(Self.source.className) as! NSObject.Type).init()
        let setSource = NSSelectorFromString(Self.source.selector)
        typealias Set = @convention(c) (AnyObject, Selector, UInt) -> Void
        unsafeBitCast(metrics.method(for: setSource), to: Set.self)(metrics, setSource, 1)

        let done: @convention(block) (NSArray?, NSError?) -> Void = { sent, error in
            guard error == nil, sent?.count ?? 0 > 0 else { return failed("WhatsApp refused this voice note. It may be too large.") }
            try? FileManager.default.removeItem(at: note.file)
            log.notice("voice note: handed to WhatsApp")
        }
        typealias Send = @convention(c) (AnyObject, Selector, NSString, AnyObject, AnyObject, AnyObject?, NSArray, Int32,
                                         AnyObject?, AnyObject?, AnyObject?, Double, Bool, AnyObject?, Bool,
                                         AnyObject?, AnyObject?, Bool, @escaping @convention(block) (NSArray?, NSError?) -> Void) -> Void
        let selector = NSSelectorFromString(Self.send.selector)
        // Media origin 1 is what WhatsApp stores for its own recordings.
        unsafeBitCast(sender.method(for: selector), to: Send.self)(
            sender, selector, note.file.path as NSString, waveform, metrics, nil, [chat], 1,
            nil, nil, nil, note.seconds, false, nil, false, nil, nil, false, done)
    }
}
