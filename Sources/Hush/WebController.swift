import AppKit
import HushCore
import WebKit

/// Owns the page: loading, links, files and the microphone.
final class WebController: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    let webView: WKWebView
    var onOfflineChange: (Bool) -> Void = { _ in }
    var onNewPage: () -> Void = {}
    var onStatus: ([String: String]) -> Void = { _ in }
    private var missedTicks = 0
    private var saves: [ObjectIdentifier: (temporary: URL, chosen: URL)] = [:]

    private let home: URL = {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["HUSH_URL"], let u = URL(string: s) { return u }
        #endif
        return URL(string: "https://\(whatsAppHost)/")!
    }()

    override init() {
        let config = WKWebViewConfiguration()
        // Same engine as Safari; without its version WhatsApp Web says the browser is out of date.
        let safari = Bundle(path: "/Applications/Safari.app")?.infoDictionary?["CFBundleShortVersionString"] as? String
        config.applicationNameForUserAgent = "Version/\(safari ?? "18.0") Safari/605.1.15"
        let scripts = ["hush-core", "hush-adapter"].map { name -> String in
            guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { fatalError("\(name).js is missing from the app") }
            return text
        }
        let start = "window.hush = createHush(createAdapter(window), { ticks: true, typing: true, deleted: true });"
        config.userContentController.addUserScript(
            WKUserScript(source: (scripts + [start]).joined(separator: "\n"), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    func load() { webView.load(URLRequest(url: home)) }

    // MARK: Loading

    func webView(_ w: WKWebView, didCommit n: WKNavigation!) {
        missedTicks = 0
        onNewPage()
        onOfflineChange(false)
    }

    /// Asks the page how each privacy control is doing. Driven from here because hidden pages slow their own timers.
    func tick() {
        webView.evaluateJavaScript("window.hush.tick(1)") { [weak self] result, _ in
            guard let self else { return }
            if let status = result as? [String: String] {
                self.missedTicks = 0
                return self.onStatus(status)
            }
            self.missedTicks += 1
            let state = self.missedTicks >= 20 ? "broken" : "pending"
            self.onStatus(["ticks": state, "typing": state, "deleted": state])
        }
    }

    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError error: Error) {
        // Cancelled loads and loads turned into downloads are not connection problems.
        let e = error as NSError
        if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
        onOfflineChange(true)
    }

    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { load() }

    // MARK: Links

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction,
                 decisionHandler done: @escaping (WKNavigationActionPolicy) -> Void) {
        if a.shouldPerformDownload { return done(.download) }
        guard let url = a.request.url else { return done(.cancel) }
        if let frame = a.targetFrame {
            if !frame.isMainFrame || url == home { return done(.allow) }
            let action = linkAction(for: url)
            if action == .openInBrowser { NSWorkspace.shared.open(url) }
            return done(action == .stay ? .allow : .cancel)
        }
        // A new window: keep WhatsApp here, send everything else to the browser.
        switch linkAction(for: url) {
        case .stay: w.load(a.request)
        case .openInBrowser: NSWorkspace.shared.open(url)
        case .block: break
        }
        done(.cancel)
    }

    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse,
                 decisionHandler done: @escaping (WKNavigationResponsePolicy) -> Void) {
        done(r.canShowMIMEType ? .allow : .download)
    }

    // MARK: Files and microphone

    func webView(_ w: WKWebView, runOpenPanelWith p: WKOpenPanelParameters, initiatedByFrame f: WKFrameInfo,
                 completionHandler done: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = p.allowsMultipleSelection
        panel.canChooseDirectories = p.allowsDirectories
        panel.begin { done($0 == .OK ? panel.urls : nil) }
    }

    func webView(_ w: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler done: @escaping (WKPermissionDecision) -> Void) {
        let ours = origin.protocol == "https" && origin.host == whatsAppHost
        done(ours && type == .microphone ? .grant : .deny)
    }

    func webView(_ w: WKWebView, navigationAction: WKNavigationAction, didBecome d: WKDownload) { d.delegate = self }
    func webView(_ w: WKWebView, navigationResponse: WKNavigationResponse, didBecome d: WKDownload) { d.delegate = self }

    func download(_ d: WKDownload, decideDestinationUsing r: URLResponse, suggestedFilename name: String,
                  completionHandler done: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.begin { answer in
            guard answer == .OK, let chosen = panel.url else { return done(nil) }
            // Download elsewhere first, so a failed download never destroys the file being replaced.
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            self.saves[ObjectIdentifier(d)] = (temporary, chosen)
            done(temporary)
        }
    }

    func downloadDidFinish(_ d: WKDownload) {
        guard let save = saves.removeValue(forKey: ObjectIdentifier(d)) else { return }
        do {
            if FileManager.default.fileExists(atPath: save.chosen.path) {
                _ = try FileManager.default.replaceItemAt(save.chosen, withItemAt: save.temporary)
            } else {
                try FileManager.default.moveItem(at: save.temporary, to: save.chosen)
            }
        } catch { NSAlert(error: error).runModal() }
    }

    func download(_ d: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        // No entry means the save was cancelled in the panel.
        guard let save = saves.removeValue(forKey: ObjectIdentifier(d)) else { return }
        try? FileManager.default.removeItem(at: save.temporary)
        NSAlert(error: error).runModal()
    }
}
