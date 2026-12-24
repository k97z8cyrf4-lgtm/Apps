#if DEBUG
import SwiftUI
import WebKit

/// Erfundene Inhalte für das Bildschirmfoto im Cloud-Build. Nicht in der fertigen App enthalten.
@MainActor
enum Demo {
    static let isActive = ProcessInfo.processInfo.arguments.contains("-demo-feed")
    static let showsStory = ProcessInfo.processInfo.arguments.contains("-demo-story")

    /// Für Probeläufe: `-open /pfad/`.
    static let startPath: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-open"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }()

    private static let names = ["lina.k", "tom_unterwegs", "cafe.nord", "mira", "jonas.foto"]

    static let stories: [StoryReel] = names.indices.map { index in
        StoryReel(id: "\(index + 1)", username: names[index], avatarURL: url(index), hasUnseen: index < 3)
    }

    static let storyItems: [MediaItem] = (0..<3).map { index in
        MediaItem(id: "s\(index)", imageURL: url(index + 3), videoURL: nil, aspectRatio: 9.0 / 16)
    }

    static let posts: [Post] = (0..<14).map(post)

    private static func post(_ number: Int) -> Post {
        let count = number % 2 == 0 ? 1 : 3
        let ratio = number % 4 == 0 ? 0.8 : 1
        var media: [MediaItem] = []
        for index in 0..<count {
            media.append(MediaItem(
                id: "\(number)-\(index)", imageURL: url(number + index + 1), videoURL: nil, aspectRatio: ratio
            ))
        }
        let hours = Double(number * 5 + 2)
        return Post(
            id: "\(number)",
            code: "demo\(number)",
            username: stories[number % 5].username,
            avatarURL: url(number % 5),
            media: media,
            caption: "Beispieltext für einen Post, damit man sieht, wie lange Beschreibungen umbrechen und gekürzt werden. Antippen zeigt den ganzen Text, der hier noch ein Stück weitergeht.",
            likeCount: 128 * (number + 1),
            commentCount: 7 * number + 3,
            date: Date(timeIntervalSinceNow: -3600 * hours)
        )
    }

    /// Legt den Aufbau der Seite als Datei ab, damit der Cloud-Build ihn ausgeben kann.
    static func writeDiagnosis(of webView: WKWebView, in world: WKContentWorld) {
        guard ProcessInfo.processInfo.arguments.contains("-write-diagnosis") else { return }
        Task {
            for _ in 0..<12 {
                try? await Task.sleep(for: .seconds(5))
                let script = "window.__kg ? window.__kg.diagnose() : 'Filter fehlt'"
                let result = try? await webView.evaluateJavaScript(script, in: nil, contentWorld: world)
                let file = URL.documentsDirectory.appending(path: "diagnose.txt")
                try? (result as? String ?? "keine Antwort").write(to: file, atomically: true, encoding: .utf8)
            }
        }
    }

    /// Stellt eine echte Anfrage und lädt dabei die Seite neu, wie beim Einschalten des nativen Feeds.
    /// Ohne Anmeldung ist „Bitte melde dich zuerst an“ die richtige Antwort.
    static func probe(_ browser: Browser) {
        guard ProcessInfo.processInfo.arguments.contains("-probe-api"), !hasProbed else { return }
        hasProbed = true
        Task {
            var lines: [String] = []
            for reloads in [false, true] {
                try? await Task.sleep(for: .seconds(15))
                let answer = Task { await outcome(of: browser) }
                if reloads {
                    try? await Task.sleep(for: .milliseconds(30))
                    browser.open(RouteGuard.homePath)
                }
                lines.append("neu geladen \(reloads): \(await answer.value)")
                let file = URL.documentsDirectory.appending(path: "diagnose.txt")
                try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
            }
        }
    }

    private static var hasProbed = false

    private static func outcome(of browser: Browser) async -> String {
        do {
            return JSONShape.describe(try await browser.requestAPI(InstagramAPI.timelinePath(cursor: nil)))
        } catch {
            return (error as? InstagramError)?.text ?? "\(error)"
        }
    }

    static func image(for url: URL) -> UIImage {
        let number = Int(url.host ?? "") ?? 0
        let hue = CGFloat(number * 37 % 100) / 100
        let size = CGSize(width: 400, height: 400)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(hue: hue, saturation: 0.35, brightness: 0.8, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: hue, saturation: 0.5, brightness: 0.6, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 110, y: 150, width: 360, height: 360))
        }
    }

    private static func url(_ number: Int) -> URL { URL(string: "demo://\(number)")! }
}
#endif
