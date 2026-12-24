import AVFoundation
import SwiftUI

/// Bild aus dem Netz mit kleinem Zwischenspeicher.
struct RemoteImage: View {
    let url: URL?

    @State private var image: UIImage?

    private static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 80
        return cache
    }()

    var body: some View {
        // Als overlay, damit ein großes Bild die Ansicht nicht über den Rand hinaus aufzieht.
        Color(.secondarySystemBackground)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else { return }
        #if DEBUG
        if url.scheme == "demo" {
            image = Demo.image(for: url)
            return
        }
        #endif
        if let cached = Self.cache.object(forKey: url as NSURL) {
            image = cached
            return
        }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let loaded = await UIImage(data: data)?.byPreparingForDisplay()
        else { return }
        Self.cache.setObject(loaded, forKey: url as NSURL)
        image = loaded
    }
}

/// Ein Foto oder Video. Videos starten nur auf Tippen, außer `autoplay` ist gesetzt.
struct MediaTile: View {
    let item: MediaItem
    let isActive: Bool
    var autoplay = false

    @State private var player: AVPlayer?
    @State private var isPlaying = false

    var body: some View {
        ZStack {
            RemoteImage(url: item.imageURL)
            if let player, isPlaying { PlayerSurface(player: player) }
            if item.videoURL != nil, !isPlaying {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 56))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.45))
            }
        }
        .contentShape(Rectangle())
        .modifier(TapToPlay(isOn: item.videoURL != nil && !autoplay, action: toggle))
        .onAppear { if autoplay { play() } }
        .onDisappear { stop() }
        .onChange(of: isActive) { _, active in if !active { stop() } }
    }

    private func toggle() { isPlaying ? stop() : play() }

    private func play() {
        guard let videoURL = item.videoURL, isActive else { return }
        let player = player ?? AVPlayer(url: videoURL)
        if player.currentItem?.currentTime() == player.currentItem?.duration { player.seek(to: .zero) }
        self.player = player
        isPlaying = true
        player.play()
    }

    private func stop() {
        player?.pause()
        isPlaying = false
    }
}

private struct TapToPlay: ViewModifier {
    let isOn: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if isOn {
            content
                .onTapGesture(perform: action)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Video abspielen oder anhalten")
        } else {
            content
        }
    }
}

private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: Surface, context: Context) { view.playerLayer.player = player }
}
