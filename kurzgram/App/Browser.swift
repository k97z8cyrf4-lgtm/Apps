import Combine
import UIKit
import WebKit

/// Steuert die Instagram-Webseite: Laden, Regeln anwenden, Filter einspielen.
@MainActor
final class Browser: NSObject, ObservableObject {
    @Published private(set) var url: URL?
    @Published private(set) var canGoBack = false
    @Published private(set) var errorText: String?
    @Published private(set) var profilePath = UserDefaults.standard.string(forKey: "profile-path")
    @Published private(set) var isLoggedIn = false
    /// Eine Instagram-Seite ist geladen, Anfragen für den nativen Feed sind möglich.
    @Published private(set) var isReady = false
    @Published var notice: String?

    let webView: WKWebView
    private(set) lazy var native = NativeFeed { [weak self] in
        guard let self else { throw InstagramError.unexpected("App beendet") }
        return try await self.requestAPI($0)
    }

    private let usage: UsageTimer
    private let world = WKContentWorld.defaultClient
    private var lastAllowedURL: URL?
    private var redirects: [String: Date] = [:]
    private var observers: Set<AnyCancellable> = []
    private var createTask: Task<Void, Never>?
    /// Zählt geladene Seiten, um Neuladen während einer Anfrage zu erkennen.
    private var pageNumber = 0

    /// Gesperrt und gerade nicht in den Nachrichten.
    var showsLock: Bool { usage.isLocked && !RouteGuard.isAllowedWhileLocked(url) }

    /// Der native Feed liegt über der Startseite, alles andere bleibt die Website.
    var showsNativeFeed: Bool {
        #if DEBUG
        if Demo.isActive { return !showsLock }
        #endif
        return native.isEnabled && isLoggedIn && !showsLock && url?.path == "/"
    }

    init(usage: UsageTimer) {
        self.usage = usage

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        // Sonst liefe ein Video außerhalb der App weiter, ohne auf das Limit zu zählen.
        configuration.allowsPictureInPictureMediaPlayback = false
        // Ohne diesen Zusatz hält Instagram die App für einen eingebetteten Browser.
        let version = UIDevice.current.systemVersion
        configuration.applicationNameForUserAgent = "Version/\(version) Mobile/15E148 Safari/604.1"
        webView = WKWebView(frame: .zero, configuration: configuration)

        super.init()

        let controller = configuration.userContentController
        controller.add(self, contentWorld: world, name: "kg")
        controller.addUserScript(Self.filterScript(in: world))

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        usage.shouldCount = { [weak self] in RouteGuard.countsTowardLimit(self?.url) }
        observe()
    }

    // MARK: Aktionen

    func openStartPage() {
        #if DEBUG
        Demo.probe(self)
        if let path = Demo.startPath, webView.url == nil { return open(path) }
        #endif
        guard webView.url == nil, !usage.isLocked else { return }
        open(RouteGuard.homePath)
    }

    func open(_ path: String) {
        createTask?.cancel()
        errorText = nil
        guard let target = URL(string: RouteGuard.origin + path) else { return }
        webView.load(URLRequest(url: target))
    }

    func openProfile() {
        if let profilePath, RouteGuard.isProfilePath(profilePath) {
            open(profilePath)
        } else {
            showInstagramNav("Profil noch nicht erkannt. Tippe unten auf dein Profilbild.")
        }
    }

    func reload() {
        errorText = nil
        if webView.url == nil { openStartPage() } else { webView.reload() }
    }

    func goBack() { webView.goBack() }

    /// Der Knopf zum Posten hat bei Instagram keine Adresse, deshalb wird er auf der Seite gedrückt.
    func createPost() {
        createTask?.cancel()
        createTask = Task { [weak self] in
            guard let self else { return }
            if await self.pressCreate() { return }
            if self.url?.path != "/" {
                self.webView.load(URLRequest(url: URL(string: RouteGuard.origin + RouteGuard.homePath)!))
            }
            for _ in 0..<16 {
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return }
                if await self.pressCreate() { return }
            }
            self.showInstagramNav("Knopf zum Posten nicht gefunden. Nutze die Leiste von Instagram.")
        }
    }

    func copyDiagnosis() {
        Task {
            let result = await Diagnose.copy(from: webView, in: world, native: native)
            show(result)
        }
    }

    func setNativeFeed(_ on: Bool) {
        native.setEnabled(on)
        // Nur wechseln, wenn nötig: Neuladen würde die erste Anfrage des Feeds abbrechen.
        if on, url?.path != "/" { open(RouteGuard.homePath) }
    }

    func openFeed() {
        if showsNativeFeed {
            Task { await native.refresh() }
        } else {
            open(RouteGuard.homePath)
        }
    }

    func show(_ text: String) {
        notice = text
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if self?.notice == text { self?.notice = nil }
        }
    }

    // MARK: Regeln

    private func observe() {
        // Meldet auch Seitenwechsel, bei denen Instagram nichts neu lädt.
        webView.publisher(for: \.url)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.urlChanged($0) }
            .store(in: &observers)
        webView.publisher(for: \.canGoBack)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canGoBack = $0 }
            .store(in: &observers)
        native.$isEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updatePlayback() }
            .store(in: &observers)
        native.onWarning = { [weak self] in self?.show($0) }
        webView.configuration.websiteDataStore.httpCookieStore.add(self)
        updateLogin()
        usage.$isLocked
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updatePlayback()
                // War die App beim Start gesperrt, ist nach Mitternacht noch nichts geladen.
                self?.openStartPage()
            }
            .store(in: &observers)
    }

    private func decide(_ target: URL) -> RouteGuard.Decision {
        // Älter als zehn Sekunden heißt: keine Schleife, sondern ein neuer Aufruf.
        redirects = redirects.filter { $0.value.timeIntervalSinceNow > -10 }
        return RouteGuard.decide(
            target,
            isLocked: usage.isLocked,
            previous: lastAllowedURL,
            recentlyRedirected: Set(redirects.keys)
        )
    }

    private func urlChanged(_ newURL: URL?) {
        url = newURL
        defer { updatePlayback() }
        guard let newURL else { return }

        switch decide(newURL) {
        case .allow:
            lastAllowedURL = newURL
        case let .redirect(path, key):
            redirects[key] = Date()
            // replace statt load, damit „Zurück“ nicht wieder auf der gesperrten Seite landet.
            run("location.replace('\(RouteGuard.origin)\(path)')")
        case .locked, .external, .ignore:
            break
        }
    }

    private func updatePlayback() {
        webView.setAllMediaPlaybackSuspended(showsLock || showsNativeFeed)
    }

    // MARK: Nativer Feed

    private func updateLogin() {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            let loggedIn = cookies.contains {
                $0.name == "ds_user_id" && !$0.value.isEmpty && $0.domain.hasSuffix("instagram.com")
            }
            guard let self, self.isLoggedIn != loggedIn else { return }
            self.isLoggedIn = loggedIn
            self.updatePlayback()
        }
    }

    /// Fragt aus der geladenen Seite heraus an, also mit der normalen Web-Anmeldung.
    /// Lädt die Seite währenddessen neu, geht die Antwort verloren. Dann noch einmal fragen.
    func requestAPI(_ path: String) async throws -> [String: Any] {
        for _ in 0..<2 {
            await waitUntilReady()
            let page = pageNumber
            do {
                return try await requestOnce(path)
            } catch let failure as ScriptFailure where isReady && page == pageNumber {
                throw InstagramError.unexpected(failure.reason)
            } catch is ScriptFailure {
                continue
            }
        }
        throw InstagramError.unexpected("Seite wurde neu geladen")
    }

    private struct ScriptFailure: Error { let reason: String }

    private func waitUntilReady() async {
        for _ in 0..<60 where !isReady {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func requestOnce(_ path: String) async throws -> [String: Any] {
        let value: Any?
        do {
            value = try await webView.callAsyncJavaScript(
                "return await window.__kg.api(path)", arguments: ["path": path], in: nil, contentWorld: world
            )
        } catch {
            // Der eigentliche Grund steht nur hier, die normale Beschreibung ist nichtssagend.
            let details = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
            throw ScriptFailure(reason: details ?? error.localizedDescription)
        }
        guard let answer = value as? [String: Any],
              let status = answer["status"] as? Int,
              let body = answer["body"] as? String
        else { throw InstagramError.unexpected("keine Antwort") }
        return try InstagramAPI.parse(status: status, body: body)
    }

    // MARK: Filter

    private static func filterScript(in world: WKContentWorld) -> WKUserScript {
        let css = resource("filter", "css")
        let script = resource("filter", "js")
        let config: [String: Any] = ["postsPerPage": Limits.postsPerPage, "css": css]
        let data = try! JSONSerialization.data(withJSONObject: config)
        let json = String(decoding: data, as: UTF8.self)
        return WKUserScript(
            source: "window.__KG_CONFIG = \(json);\n\(script)",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: world
        )
    }

    private static func resource(_ name: String, _ type: String) -> String {
        guard let file = Bundle.main.url(forResource: name, withExtension: type),
              let text = try? String(contentsOf: file, encoding: .utf8)
        else { fatalError("\(name).\(type) fehlt in der App") }
        return text
    }

    private func run(_ script: String) {
        webView.evaluateJavaScript(script, in: nil, in: world, completionHandler: nil)
    }

    private func pressCreate() async -> Bool {
        let result = try? await webView.evaluateJavaScript(
            "window.__kg ? window.__kg.create() : false", in: nil, contentWorld: world
        )
        return result as? Bool ?? false
    }

    private func showInstagramNav(_ text: String) {
        run("window.__kg && window.__kg.showNav(true)")
        show(text)
    }

    @objc private func pullToRefresh() {
        reload()
        webView.scrollView.refreshControl?.endRefreshing()
    }
}

// MARK: - Navigation

extension Browser: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        // Unterframes (Anmeldung, Captcha) gehören zur Seite. Ohne Zielframe ist es ein neues Fenster.
        if let frame = navigationAction.targetFrame, !frame.isMainFrame { return .allow }
        guard let target = navigationAction.request.url else { return .cancel }

        switch decide(target) {
        case .allow:
            return .allow
        case let .redirect(path, key):
            redirects[key] = Date()
            webView.load(URLRequest(url: URL(string: RouteGuard.origin + path)!))
            return .cancel
        case .locked:
            show("Bis Mitternacht sind nur Nachrichten offen.")
            return .cancel
        case .external:
            // Nur Tipps und neue Fenster verlassen die App, keine automatischen Weiterleitungen.
            if navigationAction.navigationType == .linkActivated || navigationAction.targetFrame == nil {
                _ = await UIApplication.shared.open(target)
            }
            return .cancel
        case .ignore:
            return .cancel
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        guard navigationResponse.isForMainFrame,
              let status = (navigationResponse.response as? HTTPURLResponse)?.statusCode,
              status == 429 || status >= 500
        else { return .allow }
        // Solche Antworten sind leer. Ohne Hinweis sähe man nur eine weiße Seite.
        errorText = status == 429
            ? "Instagram bremst gerade die Anfragen. Warte ein paar Minuten."
            : "Instagram hat gerade ein Problem (Fehler \(status))."
        return .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        errorText = nil
        #if DEBUG
        Demo.writeDiagnosis(of: webView, in: world)
        #endif
        pageNumber += 1
        isReady = webView.url.map(RouteGuard.isInstagram) ?? false
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isReady = false
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        // Die vorherige Seite ist noch da und kann weiter benutzt werden.
        isReady = pageNumber > 0
        let code = (error as NSError).code
        // 102: von den eigenen Regeln abgebrochen, kein Fehler.
        guard code != NSURLErrorCancelled, code != 102 else { return }
        errorText = error.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isReady = false
        webView.reload()
    }
}

extension Browser: WKHTTPCookieStoreObserver {
    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { @MainActor [weak self] in self?.updateLogin() }
    }
}

extension Browser: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Neue Fenster öffnen im selben Fenster. decidePolicyFor hat die Adresse schon geprüft.
        if let target = navigationAction.request.url,
           RouteGuard.isInstagram(target) || RouteGuard.isFacebook(target) {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

extension Browser: WKScriptMessageHandler {
    func userContentController(
        _ controller: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any],
              body["type"] as? String == "profile",
              let path = body["path"] as? String,
              RouteGuard.isProfilePath(path)
        else { return }
        profilePath = path
        UserDefaults.standard.set(path, forKey: "profile-path")
    }
}
