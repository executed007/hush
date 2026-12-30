import CoreData
import UIKit

/// Holds back ticks and typing, and keeps messages that others delete.
final class PrivacyController {
    static let shared = PrivacyController()

    let switches = Switches(defaults: .standard)
    /// Features whose blocks are in place.
    private(set) var blocked: Set<String> = []
    private let deleted = DeletedList(file: folder.appendingPathComponent("deleted"))
    private var sendTicks: ((AnyObject, NSArray) -> Void)?

    /// Runs before the app connects, so nothing slips out first.
    func start() {
        if deleted.damaged { log.error("deleted list was damaged and set aside") }
        let ticks = { [switches] in switches.isOn(.ticks) }
        sendTicks = blockTicks(Hooks.ticks, while: ticks)
        // View-once messages still report being opened, as their sender expects.
        let played = blockViews(Hooks.played, allow: { Self.answer($0, "isViewOnce") }, while: ticks)
        let statuses = blockViews(Hooks.statuses, allow: { _ in false }, while: ticks)
        if sendTicks != nil, played, statuses { blocked.insert("ticks") }
        if blockTyping(Hooks.typing, while: { [switches] in switches.isOn(.typing) }) { blocked.insert("typing") }
        // Only keep a deleted message if it can also be labelled.
        if Hooks.marker.allSatisfy(\.matches), blockDeletion(Hooks.deletion, keep: keep) {
            markDeleted()
            blocked.insert("deleted")
        }
        log.notice("blocks in place: \(self.blocked.sorted().joined(separator: ", "), privacy: .public)")
    }

    // MARK: Mark as read

    func markAsRead() {
        guard !CoverController.shared.covering else { return }
        let ui = LabelController.shared
        guard let chat = ui.openChat().flatMap({ ui.get($0, "chatSession") }) else {
            return ui.askForOneChat("Read ticks are sent for the open chat.")
        }
        guard let name = ui.get(chat, "displayName") as? String, !name.isEmpty else {
            return ui.alert("Not marked as read", "Hush couldn't tell which chat this is.")
        }
        // Ticks can't be taken back, so say who gets them.
        let box = UIAlertController(title: "Send blue ticks to \(name)?",
                                    message: "Covers the latest 200 messages from others in this chat.", preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        box.addAction(UIAlertAction(title: "Send", style: .default) { [self] _ in
            if !CoverController.shared.covering { sendTicks(for: chat) }
        })
        ui.present(box)
    }

    private func sendTicks(for chat: NSObject) {
        let ui = LabelController.shared
        guard let sendTicks, Hooks.recent.matches, let context = ui.get(chat, "userContext"), let storage = ui.get(context, "chatStorage"),
              let manager = ui.get(context, "chatManager"), let connection = ui.get(manager, "xmppConnection") else {
            log.error("mark as read: could not reach the chat")
            return ui.alert("Not marked as read", "Hush couldn't reach this chat's messages.")
        }
        typealias Fetch = @convention(c) (AnyObject, Selector, AnyObject, NSPredicate, Int, Bool) -> NSArray?
        let selector = NSSelectorFromString(Hooks.recent.selector)
        // shortcut: covers the latest 200 incoming messages, raise it if chats build up more unread than that.
        let recent = unsafeBitCast(storage.method(for: selector), to: Fetch.self)(
            storage, selector, chat, NSPredicate(format: "isFromMe == NO"), 200, false)
        guard let recent, recent.count > 0 else { return ui.alert("Nothing to mark", "This chat has no messages from others.") }
        if switches.isOn(.ticks) {
            let stored = recent.compactMap { $0 as? NSManagedObject }.filter { $0.entity.attributesByName["messageStatus"] != nil }
            log.notice("mark as read: \(readyForReadTick(stored)) played voice notes included")
        }
        // WhatsApp skips the ones it has already sent ticks for.
        sendTicks(connection, recent.reversed() as NSArray)
        log.notice("mark as read: handed over")
    }

    // MARK: Deleted messages

    private func keep(_ message: AnyObject, early: Bool) -> Bool {
        // If the deletion came first, there's nothing to keep. Statuses and your own deletions work as usual.
        guard switches.isOn(.deleted), !early, !Self.answer(message, "isIncomingStatus") else { return false }
        guard let stored = message as? NSManagedObject, stored.entity.attributesByName["isFromMe"] != nil,
              let mine = stored.value(forKey: "isFromMe") as? Bool, let id = Self.id(message) else {
            log.error("deleted: could not identify the message, so it wasn't kept")
            return false
        }
        guard !mine else { return false }
        do { try deleted.add(id) } catch { log.error("deleted: could not save the label") }
        log.notice("deleted: kept one")
        DispatchQueue.main.async(execute: redraw)
        return true
    }

    private func isDeleted(_ message: AnyObject?) -> Bool { message.flatMap(Self.id).map(deleted.contains) ?? false }

    private static func id(_ message: AnyObject) -> String? { LabelController.shared.get(message, "stanzaID") as? String }

    private static func answer(_ object: AnyObject, _ question: String) -> Bool {
        let selector = NSSelectorFromString(question)
        guard let object = object as? NSObject, object.responds(to: selector) else { return false }
        typealias Get = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(object.method(for: selector), to: Get.self)(object, selector)
    }

    private func redraw() {
        let selector = NSSelectorFromString(Hooks.redraw.selector)
        guard Hooks.redraw.matches else { return }
        let all: @convention(block) (AnyObject?) -> Bool = { _ in true }
        for screen in LabelController.shared.visible(Hooks.redraw.className) {
            _ = screen.perform(selector, with: unsafeBitCast(all, to: AnyObject.self))
        }
    }

    /// Shows WhatsApp's own "Edited" marker on these messages, reading "Deleted" instead.
    private func markDeleted() {
        func swap(_ hook: Hook, _ make: (IMP, Selector) -> Any) {
            let selector = NSSelectorFromString(hook.selector)
            let method = class_getInstanceMethod(NSClassFromString(hook.className), selector)!
            method_setImplementation(method, imp_implementationWithBlock(make(method_getImplementation(method), selector)))
        }
        typealias Ask = @convention(c) (AnyObject, Selector) -> Bool
        typealias AskAbout = @convention(c) (AnyObject, Selector, AnyObject?) -> Bool
        typealias Text = @convention(c) (AnyObject, Selector) -> NSAttributedString?
        typealias TextFor = @convention(c) (AnyObject, Selector, AnyObject?) -> NSAttributedString?
        for hook in [Hooks.editedInMessage, Hooks.editedInSnapshot] {
            swap(hook) { original, selector in
                let run = unsafeBitCast(original, to: Ask.self)
                let block: @convention(block) (AnyObject) -> Bool = { [self] in run($0, selector) || isDeleted($0) }
                return block
            }
        }
        swap(Hooks.editedInSlice) { original, selector in
            let run = unsafeBitCast(original, to: AskAbout.self)
            let block: @convention(block) (AnyObject, AnyObject?) -> Bool = { [self] in run($0, selector, $1) || isDeleted($1) }
            return block
        }
        // The word is made without saying which message it's for, so remember that around the call.
        let key = "local.hush.deleted"
        swap(Hooks.footer) { original, selector in
            let run = unsafeBitCast(original, to: TextFor.self)
            let block: @convention(block) (AnyObject, AnyObject?) -> NSAttributedString? = { [self] slice, message in
                let notes = Thread.current.threadDictionary, before = notes[key]
                notes[key] = isDeleted(message)
                defer { notes[key] = before }
                return run(slice, selector, message)
            }
            return block
        }
        swap(Hooks.editedWord) { original, selector in
            let run = unsafeBitCast(original, to: Text.self)
            let block: @convention(block) (AnyObject) -> NSAttributedString? = { slice in
                let text = run(slice, selector)
                return Thread.current.threadDictionary[key] as? Bool == true ? text.map { relabel($0, as: "Deleted") } : text
            }
            return block
        }
    }
}
