import SwiftUI

/// Zeigt die Story einer Person. Weiter nur per Tippen, danach ist Schluss:
/// kein automatischer Sprung zur nächsten Person.
struct StoryViewer: View {
    let reel: StoryReel
    let feed: NativeFeed
    let isActive: Bool
    let close: () -> Void

    @State private var items: [MediaItem] = []
    @State private var index = 0
    @State private var isLoaded = false

    var body: some View {
        ZStack {
            Color.black
            if items.indices.contains(index) {
                MediaTile(item: items[index], isActive: isActive, autoplay: true)
                    .aspectRatio(items[index].aspectRatio, contentMode: .fit)
                    .id(index)
                tapAreas
            } else if isLoaded {
                Text("Story nicht verfügbar").foregroundStyle(.white)
            } else {
                ProgressView().tint(.white)
            }
        }
        .overlay(alignment: .top) { header }
        .task {
            items = await feed.items(of: reel)
            isLoaded = true
        }
    }

    private var tapAreas: some View {
        HStack(spacing: 0) {
            Button { index = max(0, index - 1) } label: { Color.clear.contentShape(Rectangle()) }
                .accessibilityLabel("Zurück")
            Button { index + 1 < items.count ? (index += 1) : close() } label: {
                Color.clear.contentShape(Rectangle())
            }
            .accessibilityLabel("Weiter")
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(items.indices, id: \.self) { position in
                    Capsule().fill(.white.opacity(position <= index ? 1 : 0.35)).frame(height: 3)
                }
            }
            HStack(spacing: 10) {
                RemoteImage(url: reel.avatarURL).frame(width: 32, height: 32).clipShape(Circle())
                Text(reel.username).font(.subheadline.weight(.semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("Schließen")
            }
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }
}
