#if DEBUG
import SwiftUI

/// Erfundene Inhalte für das Bildschirmfoto im Cloud-Build. Nicht in der fertigen App enthalten.
@MainActor
enum Demo {
    static let isActive = ProcessInfo.processInfo.arguments.contains("-demo-feed")
    static let showsStory = ProcessInfo.processInfo.arguments.contains("-demo-story")

    static let stories = ["lina.k", "tom_unterwegs", "cafe.nord", "mira", "jonas.foto"].enumerated().map {
        StoryReel(id: "\($0.offset + 1)", username: $0.element, avatarURL: url($0.offset), hasUnseen: $0.offset < 3)
    }

    static let storyItems = (0..<3).map {
        MediaItem(id: "s\($0)", imageURL: url($0 + 3), videoURL: nil, aspectRatio: 9.0 / 16)
    }

    static let posts = (0..<14).map { number in
        Post(
            id: "\(number)",
            code: "demo\(number)",
            username: stories[number % 5].username,
            avatarURL: url(number % 5),
            media: (0..<(number % 2 == 0 ? 3 : 1)).map {
                MediaItem(id: "\(number)-\($0)", imageURL: url(number + $0 + 1), videoURL: nil, aspectRatio: 1)
            },
            caption: "Beispieltext für einen Post, damit man sieht, wie lange Beschreibungen umbrechen und gekürzt werden. Antippen zeigt den ganzen Text, der hier noch ein Stück weitergeht.",
            likeCount: 128 * (number + 1) * (number + 1),
            commentCount: 7 * number + 3,
            date: Date(timeIntervalSinceNow: -3600 * Double(number * 5 + 2))
        )
    }

    static func image(for url: URL) -> UIImage {
        let hue = Double((Int(url.host ?? "") ?? 0) * 37 % 100) / 100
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
