import Foundation

/// Ob eine Seite Zeit vom Tageslimit verbraucht.
enum Zone: Equatable {
    /// DMs und Inhalte, die Freunde per DM geschickt haben – unbegrenzt.
    case free
    /// Selbst scrollen (For You, Reels-Tab, Explore, Profile …) – zählt aufs Tageslimit.
    case limited
}

/// Was mit einer Navigation im Haupt-Frame passieren soll.
enum HostDecision: Equatable {
    case allow
    /// In Safari öffnen (fremde Links).
    case external
    /// Gar nicht öffnen (z. B. `instagram://`, das die offizielle App starten würde).
    case block
}

struct ZoneResult: Equatable {
    let zone: Zone
    /// Das aus einem DM geöffnete Element (normalisiert), das frei angeschaut werden darf.
    let sharedItem: String?
}

enum ZoneRules {
    static let inboxURL = URL(string: "https://www.instagram.com/direct/inbox/")!
    static let feedURL = URL(string: "https://www.instagram.com/")!

    /// Domains, die in der App bleiben dürfen (Instagram, Login über Facebook/Meta, CDNs).
    private static let internalDomains = ["instagram.com", "cdninstagram.com", "facebook.com", "fbcdn.net", "fbsbx.com", "meta.com"]
    /// Nur auf diesen Hosts wird nach Zonen unterschieden; alles andere (Login-Helfer, Link-Weiterleitung) ist frei.
    private static let feedHosts: Set<String> = ["instagram.com", "www.instagram.com", "m.instagram.com"]
    /// Login, Sicherheitsabfragen, Einwilligungen – sollen nie am Limit scheitern.
    private static let freePrefixes = ["/accounts/", "/challenge/", "/consent/", "/oauth/"]
    /// DM-Seiten, die keine Unterhaltung sind (von hier geöffnete Inhalte sind nicht „geschickt“).
    private static let directOverviewPaths: Set<String> = ["/direct/", "/direct/inbox/", "/direct/new/", "/direct/requests/"]
    private static let itemKinds: Set<String> = ["reel", "reels", "p", "tv"]

    static func hostDecision(for url: URL) -> HostDecision {
        switch url.scheme?.lowercased() {
        case "about", "blob", "data":
            return .allow
        case "http", "https":
            guard let host = url.host?.lowercased() else { return .block }
            return isInternal(host: host) ? .allow : .external
        default:
            return .block
        }
    }

    static func isInternal(host: String) -> Bool {
        let host = host.lowercased()
        return internalDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Ordnet eine Seite einer Zone zu.
    /// - Parameters:
    ///   - previousPath: Pfad der Seite, von der aus navigiert wurde.
    ///   - sharedItem: zuletzt aus einem DM geöffnetes Element.
    static func classify(host: String?, path rawPath: String, previousPath: String?, sharedItem: String?) -> ZoneResult {
        guard let host = host?.lowercased(), feedHosts.contains(host) else {
            return ZoneResult(zone: .free, sharedItem: sharedItem)
        }
        let path = normalize(rawPath)

        if isDirect(path) || freePrefixes.contains(where: { path.hasPrefix($0) }) {
            return ZoneResult(zone: .free, sharedItem: sharedItem)
        }

        if let root = itemRoot(path) {
            // Dasselbe geteilte Element (auch Kommentare, Zurück-Navigation) bleibt frei.
            if root == sharedItem {
                return ZoneResult(zone: .free, sharedItem: sharedItem)
            }
            // Erster Schritt aus einer DM-Unterhaltung = von Freunden geschickt.
            if let previous = previousPath.map(normalize), isThread(previous) {
                return ZoneResult(zone: .free, sharedItem: root)
            }
        }

        return ZoneResult(zone: .limited, sharedItem: sharedItem)
    }

    static func normalize(_ path: String) -> String {
        var result = path.isEmpty ? "/" : path
        if !result.hasPrefix("/") { result = "/" + result }
        if !result.hasSuffix("/") { result += "/" }
        return result
    }

    static func isDirect(_ path: String) -> Bool {
        normalize(path).hasPrefix("/direct/")
    }

    static func isThread(_ path: String) -> Bool {
        let path = normalize(path)
        return isDirect(path) && !directOverviewPaths.contains(path)
    }

    /// Kennung eines einzelnen Inhalts, unabhängig von der URL-Variante:
    /// `/reel/ABC/`, `/reels/ABC/`, `/p/ABC/comments/`, `/nutzer/p/ABC/` → `/item/ABC/`;
    /// Stories → `/stories/<nutzer>/` (Stories derselben Person bleiben frei).
    static func itemRoot(_ path: String) -> String? {
        let parts = normalize(path).split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }

        if itemKinds.contains(parts[0]) {
            return "/item/\(parts[1])/"
        }
        if parts[0] == "stories" {
            if parts[1] == "highlights" {
                return parts.count >= 3 ? "/stories/highlights/\(parts[2])/" : nil
            }
            return "/stories/\(parts[1])/"
        }
        if parts.count >= 3, ["reel", "p", "tv"].contains(parts[1]) {
            return "/item/\(parts[2])/"
        }
        return nil
    }
}
