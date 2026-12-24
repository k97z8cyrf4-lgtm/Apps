import Foundation

/// Entscheidet für jede Adresse, ob sie geöffnet werden darf.
/// Reine Logik ohne WebKit, damit sie sich vollständig testen lässt.
enum RouteGuard {
    static let origin = "https://www.instagram.com"
    static let homePath = "/?variant=following"
    static let searchPath = "/explore/search/"
    static let inboxPath = "/direct/inbox/"
    static let loginPath = "/accounts/login/"

    enum Decision: Equatable {
        case allow
        /// Stattdessen `path` öffnen. `key` verhindert Endlosschleifen, siehe `recentlyRedirected`.
        case redirect(path: String, key: String)
        /// Zeitlimit abgelaufen, diese Seite bleibt zu.
        case locked
        /// Fremde Seite, gehört in Safari.
        case external
        /// Gar nicht öffnen, z. B. „In der App öffnen“.
        case ignore
    }

    /// - Parameters:
    ///   - previous: zuletzt erlaubte Adresse. Damit wird Weiterwischen von Reel zu Reel erkannt.
    ///   - recentlyRedirected: Schlüssel gerade erst ausgeführter Umleitungen. Schickt Instagram
    ///     von dort wieder zurück, wird die Seite erlaubt statt erneut umgeleitet.
    static func decide(
        _ url: URL,
        isLocked: Bool,
        previous: URL? = nil,
        recentlyRedirected: Set<String> = []
    ) -> Decision {
        switch url.scheme?.lowercased() {
        case "http", "https": break
        case "about", "blob", "data": return .allow
        case "mailto", "tel", "sms", "facetime": return .external
        default: return .ignore
        }

        if isFacebook(url) { return isLocked ? .locked : .allow }
        guard isInstagram(url) else { return .external }

        if isLocked { return isAllowedWhileLocked(url) ? .allow : .locked }

        let parts = pathParts(url)

        if parts.isEmpty {
            if queryValue("variant", in: url) == "following" || recentlyRedirected.contains("home") {
                return .allow
            }
            return .redirect(path: homePath, key: "home")
        }

        if let reel = reelID(url) {
            if let previous, let shown = reelID(previous), shown != reel {
                return .redirect(path: "/p/\(shown)/", key: shown)
            }
            if recentlyRedirected.contains(reel) { return .allow }
            return .redirect(path: "/p/\(reel)/", key: reel)
        }

        if parts[0] == "reels" {
            return .redirect(path: homePath, key: "home")
        }

        if parts[0] == "explore" {
            if parts.count > 1, parts[1] == "search" { return .allow }
            // Leitet Instagram die Suche auf /explore/ zurück, bleibt die Seite offen.
            // Das Suchfeld ist dann nutzbar, die Vorschläge blendet filter.css aus.
            if parts.count == 1, recentlyRedirected.contains("search") { return .allow }
            return .redirect(path: searchPath, key: "search")
        }

        return .allow
    }

    /// Nachrichten und Anmeldung bleiben auch nach Ablauf des Limits erreichbar.
    static func isAllowedWhileLocked(_ url: URL?) -> Bool {
        isMessages(url) || isLogin(url)
    }

    /// Nur Inhalte zählen auf das Zeitlimit, Nachrichten und Anmeldung nicht.
    static func countsTowardLimit(_ url: URL?) -> Bool {
        guard let url, isInstagram(url) || isFacebook(url) else { return false }
        return !isAllowedWhileLocked(url)
    }

    static func isMessages(_ url: URL?) -> Bool {
        guard let url, isInstagram(url) else { return false }
        return pathParts(url).first == "direct"
    }

    static func isLogin(_ url: URL?) -> Bool {
        guard let url, isInstagram(url) else { return false }
        let parts = pathParts(url)
        guard let first = parts.first else { return false }
        if ["challenge", "auth_platform", "two_factor", "consent"].contains(first) { return true }
        return first == "accounts" && parts.count > 1
            && ["login", "onetap", "logout", "password", "two_factor"].contains(parts[1])
    }

    static func isInstagram(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        // l.instagram.com ist die Weiterleitung für Links auf fremde Seiten.
        if host == "l.instagram.com" { return false }
        return host == "instagram.com" || host.hasSuffix(".instagram.com")
    }

    static func isFacebook(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        if host == "l.facebook.com" { return false }
        return host == "facebook.com" || host.hasSuffix(".facebook.com")
    }

    /// Kennung eines einzelnen Reels: /reel/ID/, /reels/ID/ oder /name/reel/ID/.
    static func reelID(_ url: URL) -> String? {
        guard isInstagram(url) else { return nil }
        let parts = pathParts(url)
        let id: String
        if parts.count >= 2, parts[0] == "reel" || parts[0] == "reels" {
            id = parts[1]
        } else if parts.count >= 3, parts[1] == "reel" {
            id = parts[2]
        } else {
            return nil
        }
        // /reels/audio/123/ ist eine Sammlung, kein einzelnes Reel.
        guard id != "audio" else { return nil }
        return isShortcode(id) ? id : nil
    }

    /// Prüft einen Profilpfad, den die Webseite meldet, bevor die App ihn öffnet.
    static func isProfilePath(_ path: String) -> Bool {
        path.range(of: #"^/[A-Za-z0-9._]{1,30}/\z"#, options: .regularExpression) != nil
    }

    private static func isShortcode(_ text: String) -> Bool {
        text.range(of: #"^[A-Za-z0-9_-]{1,64}\z"#, options: .regularExpression) != nil
    }

    private static func pathParts(_ url: URL) -> [String] {
        url.path.split(separator: "/").map(String.init)
    }

    private static func queryValue(_ name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == name }?.value
    }
}
