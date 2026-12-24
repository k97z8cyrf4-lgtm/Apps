import Combine
import SwiftUI
import WebKit

/// Ladefortschritt – eigenes Objekt, damit nur der Ladebalken neu gezeichnet wird.
final class LoadProgress: ObservableObject {
    @Published var value: Double = 0
    @Published var isLoading = false
}

/// Hält die WebView mit Instagram, ordnet jede Seite einer Zone zu, zählt die
/// Zeit im limitierten Bereich und sperrt ihn, sobald das Tageslimit erreicht ist.
@MainActor
final class WebViewStore: NSObject, ObservableObject {
    @Published private(set) var zone: Zone = .free
    @Published var notice: String?

    weak var tracker: UsageTracker?
    let webView: WKWebView
    let progress = LoadProgress()

    private var lastPath: String?
    private var sharedItem: String?
    private var pendingNavigation: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var lastUptime = ProcessInfo.processInfo.systemUptime
    private var isActive = true
    private var cancellables = Set<AnyCancellable>()

    private static let handlerName = "ff"
    private static let scripts = ["nav", "ui"]
    private static let limitMinutes = Int(UsageTracker.dailyLimit / 60)
    static let limitNotice = "Deine \(limitMinutes) Minuten für heute sind um – Nachrichten und geteilte Reels gehen weiter."

    private enum NavKind: String {
        case load, push, replace, pop, poll
    }

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        // Ton darf ohne erneutes Tippen angehen (Instagram schaltet ihn oft verzögert ein).
        config.mediaTypesRequiringUserActionForPlayback = []
        // Damit Instagram die WebView wie mobiles Safari behandelt.
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"

        let contentController = WKUserContentController()
        for name in Self.scripts {
            if let url = Bundle.main.url(forResource: name, withExtension: "js"),
               let source = try? String(contentsOf: url, encoding: .utf8) {
                contentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            } else {
                assertionFailure("\(name).js fehlt im App-Bundle")
            }
        }
        config.userContentController = contentController

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        contentController.add(self, name: Self.handlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        // Nur bis zum ersten Laden durchsichtig (kein weißes Aufblitzen),
        // danach undurchsichtig – das scrollt deutlich flüssiger.
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.underPageBackgroundColor = .black
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }

        webView.publisher(for: \.estimatedProgress)
            .sink { [progress] in progress.value = $0 }
            .store(in: &cancellables)
        webView.publisher(for: \.isLoading)
            .sink { [progress] in progress.isLoading = $0 }
            .store(in: &cancellables)

        webView.load(URLRequest(url: ZoneRules.inboxURL))
        startTicking()
    }

    private var isLimitReached: Bool { tracker?.isExhausted ?? false }

    // MARK: - Aktionen aus der Oberfläche

    func openInbox() {
        go(to: ZoneRules.inboxURL)
    }

    func openFeed() {
        guard !isLimitReached else {
            notice = Self.limitNotice
            return
        }
        go(to: ZoneRules.feedURL)
    }

    func reload() {
        webView.reload()
    }

    func logout() {
        Task {
            await WKWebsiteDataStore.default().removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                modifiedSince: .distantPast
            )
            lastPath = nil
            sharedItem = nil
            webView.load(URLRequest(url: ZoneRules.inboxURL))
        }
    }

    /// Wechselt über Instagrams eigenen (versteckten) Link – ohne die Seite neu zu laden.
    /// Klappt das nicht, wird die Seite normal geladen.
    private func go(to url: URL) {
        let path = ZoneRules.normalize(url.path)
        pendingNavigation?.cancel()
        pendingNavigation = Task {
            let script = "window.__ffGo ? window.__ffGo(\"\(path)\") : false"
            let clicked = ((try? await webView.evaluateJavaScript(script)) as? Bool) ?? false
            guard !Task.isCancelled else { return }
            guard clicked else {
                webView.load(URLRequest(url: url))
                return
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            if ZoneRules.normalize(lastPath ?? "") != path {
                webView.load(URLRequest(url: url))
            }
        }
    }

    // MARK: - Zeitmessung

    func setActive(_ active: Bool) {
        isActive = active
        lastUptime = ProcessInfo.processInfo.systemUptime
    }

    private func startTicking() {
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.tick()
            }
        }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let delta = now - lastUptime
        lastUptime = now
        guard let tracker else { return }

        switch tracker.tick(delta: delta, countable: isActive && zone == .limited) {
        case .warning:
            notice = "Noch \(Int(UsageTracker.warningThreshold / 60)) Minuten Entdecken für heute."
        case .exhausted:
            limitReached()
        case .none:
            break
        }
    }

    /// Das Limit wurde gerade erreicht.
    private func limitReached() {
        notice = Self.limitNotice
        if zone == .limited {
            showLimitPage()
        }
    }

    // MARK: - Zonen

    private func commit(path: String, result: ZoneResult) {
        lastPath = path
        sharedItem = result.sharedItem
        if zone != result.zone {
            zone = result.zone
        }
    }

    /// Seitenwechsel innerhalb der Instagram-Web-App (ohne Neuladen), gemeldet von nav.js.
    private func handleReported(host: String, path: String, kind: NavKind) {
        let result = ZoneRules.classify(host: host, path: path, previousPath: lastPath, sharedItem: sharedItem)
        guard result.zone == .limited, isLimitReached else {
            commit(path: path, result: result)
            return
        }

        notice = Self.limitNotice
        if kind == .push {
            // Gerade erst hingesprungen → einfach zurück zur vorherigen (freien) Seite.
            pauseMedia()
            webView.evaluateJavaScript("history.back()", completionHandler: nil)
        } else {
            showLimitPage()
        }
    }

    private func pauseMedia() {
        webView.evaluateJavaScript("window.__ffPause && window.__ffPause()", completionHandler: nil)
    }

    private func showLimitPage() {
        pauseMedia()
        zone = .free
        webView.loadHTMLString(Self.limitPageHTML, baseURL: nil)
    }

    private static let limitPageHTML = """
    <!DOCTYPE html>
    <html lang="de"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <style>
    body{margin:0;min-height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;
    padding:24px;box-sizing:border-box;background:#0b1514;color:#e6f4f1;font:17px -apple-system,system-ui,sans-serif;text-align:center}
    .icon{font-size:64px}h1{margin:0;font-size:24px}p{margin:0;max-width:320px;opacity:.8;line-height:1.4}
    a{margin-top:10px;padding:14px 22px;border-radius:14px;background:#14b8a6;color:#04201d;font-weight:700;text-decoration:none}
    </style></head><body>
    <div class="icon">🌙</div>
    <h1>Für heute ist Schluss mit Scrollen</h1>
    <p>Deine \(limitMinutes) Minuten Entdecken sind aufgebraucht. Ab 0:00 Uhr geht’s weiter.</p>
    <p>Nachrichten und Reels, die dir Freunde schicken, kannst du weiterhin unbegrenzt ansehen.</p>
    <a href="https://www.instagram.com/direct/inbox/">Zu den Nachrichten</a>
    </body></html>
    """
}

// MARK: - WebKit-Delegates

extension WebViewStore: WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        // Neues Fenster (target=_blank) → wird in createWebViewWith in dieser WebView geöffnet.
        guard let frame = navigationAction.targetFrame else { return .allow }
        guard frame.isMainFrame else { return .allow }

        switch ZoneRules.hostDecision(for: url) {
        case .block:
            return .cancel
        case .external:
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            return .cancel
        case .allow:
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                return .allow
            }
            let result = ZoneRules.classify(host: url.host, path: url.path, previousPath: lastPath, sharedItem: sharedItem)
            if result.zone == .limited && isLimitReached {
                notice = Self.limitNotice
                return .cancel
            }
            commit(path: url.path, result: result)
            return .allow
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if !webView.isOpaque {
            webView.isOpaque = true
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            switch ZoneRules.hostDecision(for: url) {
            case .allow: webView.load(navigationAction.request)
            case .external: UIApplication.shared.open(url, options: [:], completionHandler: nil)
            case .block: break
            }
        }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.handlerName,
              let body = message.body as? [String: Any],
              let path = body["path"] as? String,
              let host = body["host"] as? String, !host.isEmpty,
              let kind = (body["kind"] as? String).flatMap(NavKind.init(rawValue:))
        else { return }
        handleReported(host: host, path: path, kind: kind)
    }
}
