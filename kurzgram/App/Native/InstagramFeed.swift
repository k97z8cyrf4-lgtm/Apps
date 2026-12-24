import Foundation

/// Daten und Auswertung für den nativen Feed. Reine Logik, damit sie sich testen lässt.
/// Die Schnittstelle ist inoffiziell: Fehlende Felder sind normal und dürfen nie zum Absturz führen.
struct MediaItem: Equatable, Identifiable {
    let id: String
    let imageURL: URL
    let videoURL: URL?
    /// Breite geteilt durch Höhe.
    let aspectRatio: Double
}

struct Post: Equatable, Identifiable {
    let id: String
    let code: String
    let username: String
    let avatarURL: URL?
    let media: [MediaItem]
    let caption: String
    let likeCount: Int?
    let commentCount: Int?
    let date: Date?
}

struct StoryReel: Equatable, Identifiable {
    let id: String
    let username: String
    let avatarURL: URL?
    let hasUnseen: Bool
}

enum InstagramError: Error, Equatable {
    case notLoggedIn
    /// Instagram verlangt eine Bestätigung oder bremst. Dann keine weiteren Anfragen.
    case warned
    case unexpected(String)

    var text: String {
        switch self {
        case .notLoggedIn: "Bitte melde dich zuerst an."
        case .warned: "Instagram hat die Anfragen gebremst. Der native Feed ist jetzt aus."
        case let .unexpected(detail): "Instagram hat anders geantwortet als erwartet (\(detail))."
        }
    }
}

enum InstagramAPI {
    static let storiesPath = "/api/v1/feed/reels_tray/"

    static func timelinePath(cursor: String?) -> String {
        guard let cursor else { return "/api/v1/feed/timeline/" }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        let value = cursor.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return "/api/v1/feed/timeline/?max_id=\(value)"
    }

    static func storyPath(reelID: String) -> String? {
        guard !reelID.isEmpty, reelID.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return "/api/v1/feed/reels_media/?reel_ids=\(reelID)"
    }

    // MARK: Antworten

    static func parse(status: Int, body: String) throws -> [String: Any] {
        let json = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]
        let message = (json?["message"] as? String ?? "").lowercased()

        if message.contains("login_required") || json?["require_login"] as? Bool == true {
            throw InstagramError.notLoggedIn
        }
        let warnings = ["challenge", "checkpoint", "feedback_required", "wait a few minutes"]
        if status == 429 || json?["spam"] as? Bool == true || warnings.contains(where: message.contains) {
            throw InstagramError.warned
        }
        guard (200..<300).contains(status) else { throw InstagramError.unexpected("Status \(status)") }
        // Statt Daten kommt eine Webseite, wenn die Anmeldung abgelaufen ist.
        guard let json else { throw InstagramError.unexpected("keine Daten") }
        return json
    }

    static func timeline(_ json: [String: Any]) throws -> (posts: [Post], cursor: String?) {
        guard let items = json["feed_items"] as? [[String: Any]] else {
            throw InstagramError.unexpected("kein Feed")
        }
        // Vorschläge stehen unter anderen Schlüsseln und fallen damit weg.
        let posts = items.compactMap { ($0["media_or_ad"] as? [String: Any]).flatMap(post) }
        let more = json["more_available"] as? Bool ?? false
        return (posts, more ? string(json["next_max_id"]) : nil)
    }

    static func stories(_ json: [String: Any]) -> [StoryReel] {
        (json["tray"] as? [[String: Any]] ?? []).compactMap { reel in
            guard let user = reel["user"] as? [String: Any],
                  let id = string(reel["id"]), storyPath(reelID: id) != nil,
                  let username = user["username"] as? String
            else { return nil }
            return StoryReel(
                id: id,
                username: username,
                avatarURL: url(user["profile_pic_url"]),
                hasUnseen: (number(reel["latest_reel_media"]) ?? 0) > (number(reel["seen"]) ?? 0)
            )
        }
    }

    static func storyItems(_ json: [String: Any], reelID: String) -> [MediaItem] {
        let byID = (json["reels"] as? [String: Any])?[reelID] as? [String: Any]
        let listed = (json["reels_media"] as? [[String: Any]])?.first { string($0["id"]) == reelID }
        let items = (byID ?? listed)?["items"] as? [[String: Any]] ?? []
        return items.compactMap(mediaItem)
    }

    static func post(_ media: [String: Any]) -> Post? {
        // Werbung
        if let ad = media["ad_id"], !(ad is NSNull) { return nil }
        guard let code = media["code"] as? String,
              let user = media["user"] as? [String: Any],
              let username = user["username"] as? String
        else { return nil }
        // Vorschläge von Accounts, denen man nicht folgt
        if let friendship = user["friendship_status"] as? [String: Any],
           friendship["following"] as? Bool == false { return nil }

        let parts = media["carousel_media"] as? [[String: Any]] ?? [media]
        let items = parts.compactMap(mediaItem)
        guard !items.isEmpty else { return nil }

        return Post(
            id: string(media["pk"]) ?? code,
            code: code,
            username: username,
            avatarURL: url(user["profile_pic_url"]),
            media: items,
            caption: (media["caption"] as? [String: Any])?["text"] as? String ?? "",
            likeCount: number(media["like_count"]).map { Int($0) },
            commentCount: number(media["comment_count"]).map { Int($0) },
            date: number(media["taken_at"]).map { Date(timeIntervalSince1970: $0) }
        )
    }

    static func mediaItem(_ media: [String: Any]) -> MediaItem? {
        let images = (media["image_versions2"] as? [String: Any])?["candidates"] as? [[String: Any]] ?? []
        guard let image = best(images), let imageURL = url(image["url"]) else { return nil }
        let width = number(media["original_width"]) ?? number(image["width"]) ?? 1
        let height = number(media["original_height"]) ?? number(image["height"]) ?? 1
        let ratio = width > 0 && height > 0 ? width / height : 1
        let videos = media["video_versions"] as? [[String: Any]] ?? []
        return MediaItem(
            id: string(media["pk"]) ?? string(media["id"]) ?? imageURL.absoluteString,
            imageURL: imageURL,
            videoURL: best(videos).flatMap { url($0["url"]) },
            aspectRatio: ratio
        )
    }

    /// Kleinste Fassung, die auf dem iPhone noch scharf ist, sonst die größte.
    private static func best(_ versions: [[String: Any]]) -> [String: Any]? {
        let sorted = versions.sorted { (number($0["width"]) ?? 0) < (number($1["width"]) ?? 0) }
        return sorted.first { (number($0["width"]) ?? 0) >= 1080 } ?? sorted.last
    }

    // MARK: Werte, die mal als Zahl und mal als Text kommen

    private static func number(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        return (value as? String).flatMap(Double.init)
    }

    private static func string(_ value: Any?) -> String? {
        if let value = value as? String { return value }
        if let value = value as? Int { return String(value) }
        return nil
    }

    private static func url(_ value: Any?) -> URL? {
        guard let text = value as? String, let url = URL(string: text), url.scheme == "https" else { return nil }
        return url
    }
}

/// Der Feed in Seiten: zeigt nie mehr als erlaubt, auch wenn Instagram mehr geliefert hat.
struct FeedList {
    private(set) var limit: Int
    private(set) var posts: [Post] = []
    private(set) var cursor: String?
    private(set) var hasMore = true
    private let pageSize: Int

    init(pageSize: Int = Limits.postsPerPage) {
        self.pageSize = pageSize
        limit = pageSize
    }

    var visible: [Post] { Array(posts.prefix(limit)) }
    var needsMore: Bool { posts.count < limit && hasMore }
    var isFinished: Bool { posts.count <= limit && !hasMore }

    mutating func append(_ page: (posts: [Post], cursor: String?)) {
        var known = Set(posts.map(\.id))
        posts += page.posts.filter { known.insert($0.id).inserted }
        // Gleiche Stelle noch einmal hieße: Endlosschleife.
        hasMore = page.cursor != nil && page.cursor != cursor
        cursor = page.cursor
    }

    mutating func showMore() {
        if posts.count >= limit { limit += pageSize }
    }
}

/// Beschreibt eine Antwort nur über Feldnamen und Typen, ohne einen einzigen Inhalt.
enum JSONShape {
    static func describe(_ value: Any, depth: Int = 0) -> String {
        let indent = String(repeating: " ", count: depth)
        if let object = value as? [String: Any] {
            guard depth < 6 else { return "{…}" }
            // Zahlen als Feldnamen sind Kennungen von Personen.
            let fields = Dictionary(object.map { (isName($0.key) ? $0.key : "#", $0.value) }) { a, _ in a }
            return "{\n" + fields.sorted { $0.key < $1.key }.map {
                "\(indent) \($0.key): \(describe($0.value, depth: depth + 1))"
            }.joined(separator: "\n") + "\n\(indent)}"
        }
        if let list = value as? [Any] {
            return "[\(list.count)] " + (list.first.map { describe($0, depth: depth) } ?? "")
        }
        if value is String { return "Text" }
        if value is NSNull { return "leer" }
        return "Zahl"
    }

    private static func isName(_ key: String) -> Bool {
        key.range(of: #"^[a-z][a-z0-9_]{0,60}\z"#, options: .regularExpression) != nil
            && key.range(of: #"[0-9]{5,}"#, options: .regularExpression) == nil
    }
}
