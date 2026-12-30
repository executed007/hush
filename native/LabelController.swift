import CoreData
import UIKit

/// Lets the owner choose the "Forwarded" label of the next message they send.
final class LabelController {
    static let shared = LabelController()

    /// The last steps before a message leaves. Every kind of message ends in one of them.
    private let sendOne = Hook(feature: "label", className: "WAMessagingService", selector: "sendMessage:", shape: "v24@0:8@16")
    private let sendMany = Hook(feature: "label", className: "WAMessagingService", selector: "sendMessages:uploadStatus:",
                                shape: "v32@0:8@16Q24")
    /// Runs before new messages are saved and drawn. Labelling later leaves the bubble the wrong size.
    private let save = Hook(feature: "label", className: "WAChatSessionTransaction", selector: "willCommit", shape: "v16@0:8")
    private let menu = Hook(feature: "label", className: "WhatsAppAppDelegate", selector: "buildMenuWithBuilder:", shape: "v24@0:8@16")
    private let needed = [
        Hook(feature: "label", className: "WAMessage", selector: "createMediaItemIfNeeded", shape: "@16@0:8"),
        Hook(feature: "label", className: "WAMutableMediaItem", selector: "updateOrCreateMetadataUsingBlock:", shape: "v24@0:8@?16"),
        Hook(feature: "label", className: "WAMutableMediaItem", selector: "decodeMetadataIgnoringCache", shape: "@16@0:8"),
        Hook(feature: "label", className: "WAMediaItemMetadata", selector: "setForwardingScore:", shape: "v20@0:8I16"),
        Hook(feature: "label", className: "WAMediaItemMetadata", selector: "forwardingScore", shape: "I16@0:8"),
        Hook(feature: "label", className: "WAMessage", selector: "setMessageOrigin:", shape: "v20@0:8i16"),
        Hook(feature: "label", className: "WAMessage", selector: "messageOrigin", shape: "i16@0:8"),
        Hook(feature: "label", className: "WAMessage", selector: "needsForwardedMessageUI", shape: "B16@0:8"),
        Hook(feature: "label", className: "WAChatViewController", selector: "chatSession", shape: "@16@0:8"),
    ]
    /// Where WhatsApp says a message came from. It ignores the score unless this says forwarded.
    private enum Origin { static let typed: UInt32 = 1, forwarded: UInt32 = 6 }
    private var available = false
    private let guarding = NSLock()
    private var next = NextLabel()
    /// Labels already given out, by message ID, so the send step can check them.
    private var given: [String: ForwardLabel] = [:]
    // Made on first use: views can't be created before the app starts.
    private lazy var strip: LabelStrip = {
        let strip = LabelStrip()
        strip.onCancel = { [self] in guarding.withLock { next.cancel() }; refresh() }
        return strip
    }()

    /// Runs before the app builds its menus.
    func start() {
        available = (needed + [sendOne, sendMany, save, menu]).allSatisfy(\.matches)
        log.notice("label functions found: \(self.available)")
        log.notice("voice note functions found: \(VoiceNoteSender.shared.available)")
        if available { hookSave(); hookSend() }
        if menu.matches { hookMenu() }
    }

    /// Called every second and after each change.
    func refresh() {
        let screen = openChat()
        let label = guarding.withLock {
            if let id = screen.flatMap(chatID) { next.opened(id) }
            return next.label
        }
        strip.show(label, on: screen)
    }

    // MARK: Creating

    private func hookSave() {
        typealias Save = @convention(c) (AnyObject, Selector) -> Void
        let selector = NSSelectorFromString(save.selector)
        let method = class_getInstanceMethod(NSClassFromString(save.className), selector)!
        let original = unsafeBitCast(method_getImplementation(method), to: Save.self)
        let block: @convention(block) (AnyObject) -> Void = { [self] transaction in
            if guarding.withLock({ next.label != nil }) { labelNewMessage(in: transaction) }
            original(transaction, selector)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// Text, photo, video, audio, contact, location, link, document, GIF and sticker. Others are notices.
    private static let kinds: Set<Int> = [0, 1, 2, 3, 4, 5, 7, 8, 11, 15]

    /// If this can't label the message, the label stays waiting and the send step deals with it.
    private func labelNewMessage(in transaction: AnyObject) {
        guard let type = NSClassFromString("WAMessage"), let chat = get(transaction, "chatSession"),
              // The chat may be a wrapper around the stored one.
              let context = get(get(chat, "managedChatSession") ?? chat, "managedObjectContext") as? NSManagedObjectContext else {
            return log.error("label: could not reach the new message before drawing")
        }
        func value(_ message: NSManagedObject, _ name: String) -> Any? {
            message.entity.attributesByName[name] == nil ? nil : message.value(forKey: name)
        }
        let new = context.insertedObjects.filter {
            $0.isKind(of: type) && value($0, "isFromMe") as? Bool == true
                && (value($0, "messageType") as? Int).map(Self.kinds.contains) == true
        }
        let first = new.min { (value($0, "messageDate") as? Date ?? .distantFuture) < (value($1, "messageDate") as? Date ?? .distantFuture) }
        guard let first, let id = messageID(first), let chat = chatID(first) else { return }
        var after = guarding.withLock { next }
        guard let label = after.take(for: chat, written: value(first, "messageDate") as? Date), apply(label, to: first) else { return }
        guarding.withLock { next = after; given[id] = label }
        log.notice("label set before drawing: \(label.rawValue)")
        DispatchQueue.main.async { self.refresh() }
    }

    private func messageID(_ message: AnyObject) -> String? {
        guard let message = message as? NSManagedObject, message.entity.attributesByName["stanzaID"] != nil else { return nil }
        return message.value(forKey: "stanzaID") as? String
    }

    // MARK: Sending

    private func hookSend() {
        typealias One = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        typealias Many = @convention(c) (AnyObject, Selector, AnyObject, UInt) -> Void
        let (oneName, many) = (NSSelectorFromString(sendOne.selector), NSSelectorFromString(sendMany.selector))
        let oneMethod = class_getInstanceMethod(NSClassFromString(sendOne.className), oneName)!
        let manyMethod = class_getInstanceMethod(NSClassFromString(sendMany.className), many)!
        let runOne = unsafeBitCast(method_getImplementation(oneMethod), to: One.self)
        let runMany = unsafeBitCast(method_getImplementation(manyMethod), to: Many.self)
        let one: @convention(block) (AnyObject, AnyObject) -> Void = { [self] service, message in
            if prepare([message]) { runOne(service, oneName, message) }
        }
        let group: @convention(block) (AnyObject, AnyObject, UInt) -> Void = { [self] service, messages, status in
            if prepare(messages as? [AnyObject] ?? []) { runMany(service, many, messages, status) }
        }
        method_setImplementation(oneMethod, imp_implementationWithBlock(one))
        method_setImplementation(manyMethod, imp_implementationWithBlock(group))
    }

    /// Labels messages about to be sent together. False means they must not be sent.
    private func prepare(_ messages: [AnyObject]) -> Bool {
        #if COUNTING
        log.notice("send step: \(messages.count) messages, label waiting: \(self.guarding.withLock { self.next.label != nil })")
        #endif
        // Each message on its own: ones sent together can belong to different chats.
        let items = messages.map { (message: $0, id: messageID($0), chat: chatID($0), written: get($0, "messageDate") as? Date) }
        var unclear = false
        let labelled = guarding.withLock {
            items.compactMap { item -> (AnyObject, ForwardLabel)? in
                if let id = item.id, let label = given[id] { return (item.message, label) }
                // Without its chat, there's no telling whether the label was meant for this message.
                if next.label != nil, item.chat == nil { unclear = true }
                guard let label = next.take(for: item.chat, written: item.written) else { return nil }
                if let id = item.id { given[id] = label }
                return (item.message, label)
            }
        }
        DispatchQueue.main.async { self.refresh() }
        guard !unclear, labelled.allSatisfy({ apply($1, to: $0) }) else { refuse(); return false }
        for (message, label) in labelled {
            log.notice("label applied: \(label.rawValue), WhatsApp will show it: \((message as? NSObject).map(self.showsLabel) ?? false)")
        }
        return true
    }

    /// Sets the score and origin, then reads both back.
    private func apply(_ label: ForwardLabel, to message: AnyObject) -> Bool {
        guard let message = message as? NSObject, let item = get(message, "createMediaItemIfNeeded") else { return false }
        func set(_ object: AnyObject?, _ name: String, _ number: UInt32) {
            let selector = NSSelectorFromString(name)
            guard let object = object as? NSObject, object.responds(to: selector) else { return }
            typealias Set = @convention(c) (AnyObject, Selector, UInt32) -> Void
            unsafeBitCast(object.method(for: selector), to: Set.self)(object, selector, number)
        }
        func number(_ object: NSObject, _ name: String) -> UInt32? {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return nil }
            typealias Get = @convention(c) (AnyObject, Selector) -> UInt32
            return unsafeBitCast(object.method(for: selector), to: Get.self)(object, selector)
        }
        let origin = label == .none ? Origin.typed : Origin.forwarded
        set(message, "setMessageOrigin:", origin)
        guard number(message, "messageOrigin") == origin else { return false }
        let change: @convention(block) (AnyObject?) -> Void = { set($0, "setForwardingScore:", label.rawValue) }
        _ = item.perform(NSSelectorFromString("updateOrCreateMetadataUsingBlock:"), with: unsafeBitCast(change, to: AnyObject.self))
        guard let saved = get(item, "decodeMetadataIgnoringCache") else { return false }
        guard number(saved, "forwardingScore") == label.rawValue else { return false }
        // Channel posts can show the label for another reason, so ask WhatsApp's own rule.
        return label != .none || !showsLabel(message)
    }

    private func showsLabel(_ message: NSObject) -> Bool {
        let selector = NSSelectorFromString("needsForwardedMessageUI")
        typealias Get = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(message.method(for: selector), to: Get.self)(message, selector)
    }

    private func refuse() {
        log.error("label could not be applied; message held")
        DispatchQueue.main.async {
            self.alert("Message not sent", "Hush couldn't set the label, so it stopped this message. Delete it from the chat: WhatsApp may try to send it again later, without your label.")
        }
    }

    // MARK: Menu

    private func hookMenu() {
        typealias Build = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        let selector = NSSelectorFromString(menu.selector)
        let method = class_getInstanceMethod(NSClassFromString(menu.className), selector)!
        let original = unsafeBitCast(method_getImplementation(method), to: Build.self)
        let block: @convention(block) (AnyObject, AnyObject) -> Void = { [self] delegate, builder in
            original(delegate, selector, builder)
            guard let builder = builder as? UIMenuBuilder, builder.system == .main else { return }
            let off: UIMenuElement.Attributes = available ? [] : .disabled
            let titles: [ForwardLabel: String] = [.none: "No Label", .forwarded: "Forwarded", .many: "Forwarded Many Times"]
            let labels = ForwardLabel.allCases.map { label in
                UIAction(title: titles[label]!, attributes: off) { [self] _ in choose(label) }
            }
            let read = UIAction(title: "Mark as Read") { _ in PrivacyController.shared.markAsRead() }
            let settings = UIMenu(options: .displayInline, children: [
                UIAction(title: "Hush Settings…") { _ in CoverController.shared.showSettings() },
            ])
            let group = UIMenu(title: "Label for Next Message", children: labels)
            let voice = UIAction(title: "Send Audio as Voice Note…", attributes: VoiceNoteSender.shared.available ? [] : .disabled) { _ in
                VoiceNoteSender.shared.choose()
            }
            builder.insertSibling(UIMenu(title: "Privacy", identifier: .init("local.hush.menu"), children: [read, group, voice, settings]), afterMenu: .view)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private func choose(_ label: ForwardLabel) {
        guard !CoverController.shared.covering else { return }
        guard let id = openChat().flatMap(chatID) else { return askForOneChat("The label applies to the next message in the open chat.") }
        guarding.withLock { next.choose(label, chat: id) }
        log.notice("label chosen: \(label.rawValue)")
        refresh()
    }

    // MARK: Finding the chat

    /// Nil if windows show different chats, because Hush can't tell which one is meant.
    func openChat() -> UIViewController? {
        let screens = visible("WAChatViewController")
        return Set(screens.map(chatID)).count == 1 ? screens.first : nil
    }

    func askForOneChat(_ why: String) {
        visible("WAChatViewController").isEmpty
            ? alert("Open a chat first", why)
            : alert("Several chats are open", "Close the other chat windows, so Hush knows which chat you mean.")
    }

    /// The screens of this kind on show, at most one per window.
    func visible(_ className: String) -> [UIViewController] {
        guard let type = NSClassFromString(className) else { return [] }
        func find(_ c: UIViewController) -> UIViewController? {
            if c.isKind(of: type), c.viewIfLoaded?.window != nil { return c }
            return c.children.lazy.compactMap(find).first ?? c.presentedViewController.flatMap(find)
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).compactMap { $0.rootViewController.flatMap(find) }
    }

    /// Works for a message or a chat screen: both know their chat.
    private func chatID(_ owner: AnyObject) -> String? {
        guard let chat = get(owner, "chatSession"), let jid = get(chat, "contactJID") else { return nil }
        return jid as? String ?? get(jid, "stringRepresentation") as? String
    }

    func get(_ object: AnyObject, _ name: String) -> NSObject? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue() as? NSObject
    }

    func alert(_ title: String, _ text: String) {
        let box = UIAlertController(title: title, message: text, preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "OK", style: .default))
        present(box)
    }

    func present(_ screen: UIViewController) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.compactMap(\.keyWindow).first?.rootViewController
        while let above = top?.presentedViewController { top = above }
        top?.present(screen, animated: true)
    }
}

/// Shows that a label is waiting, just above the message box.
private final class LabelStrip: UIVisualEffectView {
    var onCancel: () -> Void = {}
    private let text = UILabel()

    init() {
        super.init(effect: UIBlurEffect(style: .systemThickMaterial))
        layer.cornerRadius = 10
        clipsToBounds = true
        text.font = .preferredFont(forTextStyle: .callout)
        text.adjustsFontForContentSizeCategory = true
        let cancel = UIButton(configuration: .plain(), primaryAction: UIAction(title: "Cancel") { [weak self] _ in self?.onCancel() })
        let row = UIStackView(arrangedSubviews: [text, cancel])
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -4),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),
        ])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ label: ForwardLabel?, on chat: UIViewController?) {
        guard let label, let view = chat?.view else { return removeFromSuperview() }
        let words: [ForwardLabel: String] = [.none: "no label", .forwarded: "“Forwarded”", .many: "“Forwarded many times”"]
        let new = "Next message: \(words[label]!)"
        if text.text != new || superview == nil { UIAccessibility.post(notification: .announcement, argument: new) }
        text.text = new
        guard superview !== view else { return view.bringSubviewToFront(self) }
        removeFromSuperview()
        view.addSubview(self)
        let bar = Self.messageBox(in: view)
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo: view.centerXAnchor),
            bar.map { bottomAnchor.constraint(equalTo: $0.topAnchor, constant: -8) }
                ?? topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
        ])
    }

    private static func messageBox(in view: UIView) -> UIView? {
        guard let type = NSClassFromString("WAChatBar") else { return nil }
        for child in view.subviews {
            if child.isKind(of: type) { return child }
            if let found = messageBox(in: child) { return found }
        }
        return nil
    }
}
