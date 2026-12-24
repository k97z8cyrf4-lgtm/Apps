import Combine
import Foundation

/// Lädt Feed und Stories für die native Ansicht. Nur lesend.
@MainActor
final class NativeFeed: ObservableObject {
    @Published private(set) var isEnabled = UserDefaults.standard.bool(forKey: "native-feed")
    @Published private(set) var list = FeedList()
    @Published private(set) var stories: [StoryReel] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    /// Meldet, dass sich der native Feed selbst abgeschaltet hat.
    var onWarning: (String) -> Void = { _ in }

    /// Aufbau der letzten Antwort ohne Inhalte, für die Diagnose.
    private(set) var lastShape: String?

    private let request: (String) async throws -> [String: Any]

    init(request: @escaping (String) async throws -> [String: Any]) {
        self.request = request
        #if DEBUG
        if Demo.isActive {
            isEnabled = true
            list.append((Demo.posts, nil))
            stories = Demo.stories
        }
        #endif
    }

    func setEnabled(_ on: Bool) {
        isEnabled = on
        errorText = nil
        UserDefaults.standard.set(on, forKey: "native-feed")
    }

    func loadIfNeeded() async {
        guard isEnabled, list.posts.isEmpty, list.hasMore, errorText == nil else { return }
        await refresh()
    }

    func refresh() async {
        guard !isLoading else { return }
        var fresh = FeedList()
        await load {
            try await self.fill(&fresh)
            self.list = fresh
            // Fehlen nur die Stories, bleibt der Feed trotzdem nutzbar.
            do {
                self.stories = InstagramAPI.stories(try await self.fetch(InstagramAPI.storiesPath))
            } catch InstagramError.warned {
                throw InstagramError.warned
            } catch {
                self.stories = []
            }
        }
    }

    func showMore() async {
        guard !isLoading else { return }
        var next = list
        next.showMore()
        await load {
            try await self.fill(&next)
            self.list = next
        }
    }

    func items(of reel: StoryReel) async -> [MediaItem] {
        #if DEBUG
        if Demo.isActive { return Demo.storyItems }
        #endif
        guard let path = InstagramAPI.storyPath(reelID: reel.id) else { return [] }
        do {
            return InstagramAPI.storyItems(try await fetch(path), reelID: reel.id)
        } catch {
            handle(error)
            return []
        }
    }

    /// Filtert Instagram viel heraus, braucht eine Seite mehrere Anfragen. Fünf sind das Maximum pro Tipp.
    private func fill(_ list: inout FeedList) async throws {
        var requests = 0
        while list.needsMore, requests < 5 {
            requests += 1
            list.append(try InstagramAPI.timeline(try await fetch(InstagramAPI.timelinePath(cursor: list.cursor))))
        }
    }

    private func fetch(_ path: String) async throws -> [String: Any] {
        let json = try await request(path)
        lastShape = JSONShape.describe(json)
        return json
    }

    private func load(_ work: () async throws -> Void) async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do { try await work() } catch { handle(error) }
    }

    private func handle(_ error: Error) {
        guard let known = error as? InstagramError else {
            errorText = error.localizedDescription
            return
        }
        if known == .warned {
            setEnabled(false)
            onWarning(known.text)
        } else {
            errorText = known.text
        }
    }
}
