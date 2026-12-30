import LocalAuthentication
import SwiftUI

/// Keeps an opaque screen over every WhatsApp window while chats must stay hidden.
final class CoverController {
    static let shared = CoverController()

    private var lock: LockPolicy = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HUSH_UNLOCKED"] != nil { return LockPolicy(enabled: false) }
        #endif
        return LockPolicy(enabled: PrivacyController.shared.switches.isOn(.lock))
    }()
    private var state: [String: String] = ["lock": "working"]
    private var acknowledged = false
    /// Kept while asking: macOS may cancel the request otherwise.
    private var asking: LAContext?
    private var problem: String?
    private var hidden: [UIWindow] = []
    private(set) var covering = true
    private var windows: [ObjectIdentifier: (scene: UIWindowScene, window: UIWindow, screen: CoverScreen)] = [:]

    func start() {
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ center: NotificationCenter = center, _ run: @escaping (Notification) -> Void) {
            center.addObserver(forName: name, object: nil, queue: nil, using: run)
        }
        on(UIApplication.didFinishLaunchingNotification) { [self] _ in
            state.merge(status(of: Hooks.all, blocked: PrivacyController.shared.blocked)) { $1 }
            for (feature, status) in state.sorted(by: <) { log.notice("\(feature, privacy: .public): \(status, privacy: .public)") }
            #if COUNTING
            startCounting()
            #endif
            watchSleep(on)
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] _ in refresh(); LabelController.shared.refresh() }
            refresh()
        }
        on(UIScene.willConnectNotification) { [self] in add($0.object); refresh() }
        on(UIScene.didDisconnectNotification) { [self] in
            if let scene = $0.object as? UIScene { windows[ObjectIdentifier(scene)] = nil }
        }
        // UIKit keeps Mac windows "active" in the background, so use the Mac's own notifications.
        on(.init("NSApplicationDidResignActiveNotification")) { [self] _ in lock.resignedActive(at: Date()) }
        on(.init("NSApplicationDidBecomeActiveNotification")) { [self] _ in lock.becameActive(at: Date()); refresh() }
    }

    private func watchSleep(_ on: (Notification.Name, NotificationCenter, @escaping (Notification) -> Void) -> Void) {
        guard let workspace = NSClassFromString("NSWorkspace")?.value(forKey: "sharedWorkspace") as? NSObject,
              let center = workspace.value(forKey: "notificationCenter") as? NotificationCenter else {
            return log.error("can't watch for sleep")
        }
        on(.init("NSWorkspaceWillSleepNotification"), center) { [self] _ in lock.slept(); refresh() }
    }

    private func add(_ object: Any?) {
        guard let scene = object as? UIWindowScene, windows[ObjectIdentifier(scene)] == nil else { return }
        let screen = CoverScreen()
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .init(.greatestFiniteMagnitude)
        window.rootViewController = screen
        windows[ObjectIdentifier(scene)] = (scene, window, screen)
    }

    private func refresh() {
        UIApplication.shared.connectedScenes.forEach(add)
        let current = cover(locked: lock.isLocked(at: Date()), offline: false,
                            enabled: PrivacyController.shared.switches.on, status: state, acknowledged: acknowledged)
        if current != .lock { problem = nil }
        covering = current != .none
        for (scene, window, screen) in windows.values {
            if current == .none {
                guard !window.isHidden else { continue }
                let restored = hidden.filter { $0.windowScene === scene }
                hidden.removeAll { $0.windowScene === scene || $0.windowScene == nil }
                restored.forEach { $0.isHidden = false }
                window.isHidden = true
                restored.first?.makeKey()
            } else {
                screen.show(current, problem: problem, unlock: unlock) { [self] in acknowledged = true; refresh() }
                window.isHidden = false
                // Hidden, not just covered: VoiceOver and other apps can read a window through a cover.
                for other in scene.windows where other !== window && !other.isHidden {
                    other.isHidden = true
                    hidden.append(other)
                }
                // Keeps typing away from the chat underneath.
                if scene.keyWindow !== window { window.makeKey() }
            }
        }
    }

    func settingsChanged() {
        lock.enabled = PrivacyController.shared.switches.isOn(.lock)
        refresh()
    }

    func showSettings() {
        guard !covering else { return }
        let ui = LabelController.shared
        let screen = UIHostingController(rootView: AnyView(EmptyView()))
        screen.rootView = AnyView(SettingsPanel(status: state) { [weak screen] in screen?.dismiss(animated: true) })
        screen.modalPresentationStyle = .formSheet
        screen.preferredContentSize = screen.sizeThatFits(in: CGSize(width: 460, height: 10_000))
        ui.present(screen)
    }

    private func unlock() {
        guard asking == nil else { return }
        let context = LAContext()
        asking = context
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "show your chats") { ok, error in
            DispatchQueue.main.async { [self] in
                asking = nil
                if ok { lock.unlocked() } else { problem = error?.localizedDescription }
                refresh()
            }
        }
    }
}

private final class CoverScreen: UIViewController {
    private let heading = UILabel(), detail = UILabel(), button = UIButton(configuration: .filled())
    private var action: () -> Void = {}

    override func viewDidLoad() {
        view.backgroundColor = .systemBackground
        view.accessibilityViewIsModal = true
        heading.font = .preferredFont(forTextStyle: .title1)
        heading.accessibilityTraits = .header
        detail.font = .preferredFont(forTextStyle: .body)
        detail.textColor = .secondaryLabel
        for label in [heading, detail] {
            label.numberOfLines = 0
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
        }
        button.addAction(UIAction { [weak self] _ in self?.action() }, for: .primaryActionTriggered)
        let stack = UIStackView(arrangedSubviews: [heading, detail, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 20),
        ])
    }

    func show(_ cover: Cover, problem: String?, unlock: @escaping () -> Void, proceed: @escaping () -> Void) {
        loadViewIfNeeded()
        switch cover {
        case .none, .offline: break // the native app shows its own offline state
        case .lock: set("Hush is locked", problem ?? "Unlock to see your chats.", "Unlock", unlock)
        case .checking: set("Getting ready", "Your chats appear once the privacy controls are working.", nil, {})
        case .warning(let names):
            let labels = ["ticks": "blocking blue ticks", "typing": "hiding typing"]
            set("Some privacy controls aren't working",
                "Not working: \(names.map { labels[$0] ?? $0 }.joined(separator: ", ")). If you continue, people may see when you read or type.",
                "Continue anyway", proceed)
        }
    }

    private func set(_ title: String, _ text: String, _ label: String?, _ run: @escaping () -> Void) {
        action = run
        guard heading.text != title || detail.text != text else { return }
        heading.text = title
        detail.text = text
        button.isHidden = label == nil
        button.configuration?.title = label
    }
}
