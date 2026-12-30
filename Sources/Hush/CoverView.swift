import AppKit
import HushCore

/// Opaque screen shown instead of the chats.
final class CoverView: NSView {
    var onUnlock: () -> Void = {}
    var onContinue: () -> Void = {}
    var onRetry: () -> Void = {}

    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private var action: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 24, weight: .semibold)
        detail.alignment = .center
        detail.textColor = .secondaryLabelColor
        detail.preferredMaxLayoutWidth = 420
        button.target = self
        button.action = #selector(pressed)
        button.controlSize = .large
        let stack = NSStackView(views: [title, detail, button])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            detail.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        ])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }

    func show(_ cover: Cover) {
        isHidden = cover == .none
        switch cover {
        case .none: break
        case .lock: set("Hush is locked", "Unlock to see your chats.", "Unlock", onUnlock, returnKey: true)
        case .checking: set("Getting ready", "Your chats appear once the privacy controls are working.", nil, {})
        case .warning(let names):
            // No Return key here: continuing may send blue ticks, so it takes a deliberate click.
            let labels = ["ticks": "blocking blue ticks", "typing": "hiding typing"]
            set("Some privacy controls aren't working",
                "Not working: \(names.map { labels[$0] ?? $0 }.joined(separator: ", ")). If you continue, people may see when you read or type.",
                "Continue anyway", onContinue)
        case .offline: set("Can't reach WhatsApp", "Check your internet connection, then try again.", "Retry", onRetry, returnKey: true)
        }
    }

    /// Shows a short problem under the current title, e.g. why unlocking failed.
    func explain(_ text: String) { detail.stringValue = text }

    private func set(_ t: String, _ d: String, _ b: String?, _ a: @escaping () -> Void, returnKey: Bool = false) {
        title.stringValue = t
        detail.stringValue = d
        button.isHidden = b == nil
        button.title = b ?? ""
        button.keyEquivalent = returnKey ? "\r" : ""
        action = a
    }

    @objc private func pressed() { action() }
}
