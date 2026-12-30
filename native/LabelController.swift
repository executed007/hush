import UIKit

/// Lets the owner choose the "Forwarded" label of the next message they send.
final class LabelController {
    static let shared = LabelController()

    /// The last steps before a message leaves. Every kind of message ends in one of them.
    private let sendOne = Hook(feature: "label", className: "WAMessagingService", selector: "sendMessage:", shape: "v24@0:8@16")
    private let sendMany = Hook(feature: "label", className: "WAMessagingService", selector: "sendMessages:uploadStatus:",
                                shape: "v32@0:8@16Q24")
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
    // Made on first use: views can't be created before the app starts.
    private lazy var strip: LabelStrip = {
        let strip = LabelStrip()
        strip.onCancel = { [self] in guarding.withLock { next.cancel() }; refresh() }
        return strip
    }()

    /// Runs before the app builds its menus.
    func start() {
        available = (needed + [sendOne, sendMany, menu]).allSatisfy(\.matches)
        log.notice("label functions found: \(self.available)")
        if available { hookSend() }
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
        guard let first = messages.first else { return true }
        let chat = chatID(first)
        let (waiting, label) = guarding.withLock {
            (next.label, next.take(for: chat, written: get(first, "messageDate") as? Date))
        }
        DispatchQueue.main.async { self.refresh() }
        // Without its chat, there's no telling whether the label was meant for this message.
        if waiting != nil, chat == nil { refuse(); return false }
        guard let label else { return true }
        guard messages.allSatisfy({ apply(label, to: $0) }) else { refuse(); return false }
        let shown = messages.compactMap { $0 as? NSObject }.allSatisfy(showsLabel)
        log.notice("label applied: \(label.rawValue) to \(messages.count), WhatsApp will show it: \(shown)")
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
            let group = UIMenu(title: "Label for Next Message", children: labels)
            builder.insertSibling(UIMenu(title: "Privacy", identifier: .init("local.hush.menu"), children: [group]), afterMenu: .view)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private func choose(_ label: ForwardLabel) {
        guard !CoverController.shared.covering else { return }
        guard let id = openChat().flatMap(chatID) else { return alert("Open a chat first", "The label applies to the next message in the open chat.") }
        guarding.withLock { next.choose(label, chat: id) }
        log.notice("label chosen: \(label.rawValue)")
        refresh()
    }

    // MARK: Finding the chat

    private func openChat() -> UIViewController? {
        guard let type = NSClassFromString("WAChatViewController") else { return nil }
        func find(_ c: UIViewController) -> UIViewController? {
            if c.isKind(of: type), c.viewIfLoaded?.window != nil { return c }
            return c.children.lazy.compactMap(find).first ?? c.presentedViewController.flatMap(find)
        }
        return UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).compactMap { $0.rootViewController.flatMap(find) }.first
    }

    /// Works for a message or a chat screen: both know their chat.
    private func chatID(_ owner: AnyObject) -> String? {
        guard let chat = get(owner, "chatSession"), let jid = get(chat, "contactJID") else { return nil }
        return jid as? String ?? get(jid, "stringRepresentation") as? String
    }

    private func get(_ object: AnyObject, _ name: String) -> NSObject? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue() as? NSObject
    }

    private func alert(_ title: String, _ text: String) {
        let box = UIAlertController(title: title, message: text, preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "OK", style: .default))
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.compactMap(\.keyWindow).first?.rootViewController
        while let above = top?.presentedViewController { top = above }
        top?.present(box, animated: true)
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
