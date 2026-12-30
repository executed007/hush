import AppKit
import HushCore
import LocalAuthentication

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let web = WebController()
    private let coverView = CoverView()
    private var lock: LockPolicy = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HUSH_UNLOCKED"] != nil { return LockPolicy(enabled: false) }
        #endif
        return LockPolicy(enabled: true)
    }()
    private var offline = false
    private var status: [String: String] = [:]
    private var acknowledged = false
    private var shown: Cover?
    private var unlocking = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
        for view in [web.webView, coverView] as [NSView] {
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        window = NSWindow(contentRect: content.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Hush"
        window.contentView = content
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 700, height: 500)
        window.center()
        window.setFrameAutosaveName("main")

        coverView.onUnlock = { [weak self] in self?.unlock() }
        coverView.onRetry = { [weak self] in self?.web.load() }
        coverView.onContinue = { [weak self] in self?.acknowledged = true; self?.refresh() }
        web.onNewPage = { [weak self] in self?.status = [:]; self?.acknowledged = false; self?.refresh() }
        web.onStatus = { [weak self] in self?.status = $0; self?.refresh() }
        web.onOfflineChange = { [weak self] in self?.offline = $0; self?.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.lock.slept(); self?.refresh() }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.web.tick()
            self?.refresh()
        }

        NSApp.mainMenu = makeMenu()
        refresh()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        web.load()
    }

    func applicationDidResignActive(_ n: Notification) { lock.resignedActive(at: Date()) }
    func applicationDidBecomeActive(_ n: Notification) { lock.becameActive(at: Date()); refresh() }
    // Closing the window keeps Hush running, so deletions are still caught.
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        return true
    }

    private func refresh() {
        guard window != nil else { return }
        let cover = HushCore.cover(locked: lock.isLocked(at: Date()), offline: offline,
                                   enabled: ["ticks", "typing", "deleted", "lock"], status: status,
                                   acknowledged: acknowledged)
        guard cover != shown else { return }
        shown = cover
        web.webView.isHidden = cover != .none
        coverView.show(cover)
        window.makeFirstResponder(cover == .none ? web.webView : nil)
    }

    private func unlock() {
        guard !unlocking else { return }
        unlocking = true
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "show your chats") { ok, error in
            DispatchQueue.main.async {
                self.unlocking = false
                if ok { self.lock.unlocked(); self.refresh() }
                else if let error { self.coverView.explain(error.localizedDescription) }
            }
        }
    }

    @objc private func reload() { web.load() }

    private func makeMenu() -> NSMenu {
        func item(_ title: String, _ action: Selector, _ key: String, _ target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = target
            return i
        }
        let menus: [(String, [NSMenuItem])] = [
            ("Hush", [item("Hide Hush", #selector(NSApplication.hide(_:)), "h"),
                      item("Quit Hush", #selector(NSApplication.terminate(_:)), "q")]),
            ("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "Z"),
                      item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                      item("Paste", #selector(NSText.paste(_:)), "v"),
                      item("Select All", #selector(NSText.selectAll(_:)), "a")]),
            ("Window", [item("Reload", #selector(reload), "r", self),
                        item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
                        item("Close", #selector(NSWindow.performClose(_:)), "w")]),
        ]
        let bar = NSMenu()
        for (title, items) in menus {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem()
            holder.submenu = menu
            bar.addItem(holder)
        }
        return bar
    }
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
