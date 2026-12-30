import UIKit

/// Lets the owner choose the "Forwarded" label of the next message they send.
final class LabelController {
    static let shared = LabelController()

    private let send = Hook(feature: "label", className: "WAMessageSender", selector: "sendMessage:transaction:", shape: "v32@0:8@16@24")
    private let menu = Hook(feature: "label", className: "WhatsAppAppDelegate", selector: "buildMenuWithBuilder:", shape: "v24@0:8@16")
    private let needed = [
        Hook(feature: "label", className: "WAMessage", selector: "createMediaItemIfNeeded", shape: "@16@0:8"),
        Hook(feature: "label", className: "WAMutableMediaItem", selector: "updateOrCreateMetadataUsingBlock:", shape: "v24@0:8@?16"),
        Hook(feature: "label", className: "WAMutableMediaItem", selector: "decodeMetadataIgnoringCache", shape: "@16@0:8"),
        Hook(feature: "label", className: "WAMediaItemMetadata", selector: "setForwardingScore:", shape: "v20@0:8I16"),
        Hook(feature: "label", className: "WAMediaItemMetadata", selector: "forwardingScore", shape: "I16@0:8"),
        Hook(feature: "label", className: "WAChatViewController", selector: "chatSession", shape: "@16@0:8"),
    ]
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
        available = (needed + [send, menu]).allSatisfy(\.matches)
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
        typealias Send = @convention(c) (AnyObject, Selector, AnyObject, AnyObject?) -> Void
        let selector = NSSelectorFromString(send.selector)
        let method = class_getInstanceMethod(NSClassFromString(send.className), selector)!
        let original = unsafeBitCast(method_getImplementation(method), to: Send.self)
        let block: @convention(block) (AnyObject, AnyObject, AnyObject?) -> Void = { [self] sender, message, transaction in
            let chat = chatID(message)
            let (chosen, label) = guarding.withLock { (next.label, next.take(for: chat)) }
            DispatchQueue.main.async { self.refresh() }
            if let label, !apply(label, to: message) { return refuse() }
            // Can't tell which chat this is, so can't tell whether the label was meant for it.
            if chosen != nil, label == nil, chat == nil { return refuse() }
            if let label { log.notice("label applied: \(label.rawValue)") }
            original(sender, selector, message, transaction)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// Sets the score, then reads it back from the saved form, which is what gets sent.
    private func apply(_ label: ForwardLabel, to message: AnyObject) -> Bool {
        guard let item = get(message, "createMediaItemIfNeeded") else { return false }
        let change: @convention(block) (AnyObject?) -> Void = { metadata in
            guard let metadata = metadata as? NSObject else { return }
            let selector = NSSelectorFromString("setForwardingScore:")
            guard metadata.responds(to: selector) else { return }
            typealias Set = @convention(c) (AnyObject, Selector, UInt32) -> Void
            unsafeBitCast(metadata.method(for: selector), to: Set.self)(metadata, selector, label.rawValue)
        }
        _ = item.perform(NSSelectorFromString("updateOrCreateMetadataUsingBlock:"), with: unsafeBitCast(change, to: AnyObject.self))
        guard let saved = get(item, "decodeMetadataIgnoringCache") else { return false }
        let selector = NSSelectorFromString("forwardingScore")
        guard saved.responds(to: selector) else { return false }
        typealias Get = @convention(c) (AnyObject, Selector) -> UInt32
        return unsafeBitCast(saved.method(for: selector), to: Get.self)(saved, selector) == label.rawValue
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
