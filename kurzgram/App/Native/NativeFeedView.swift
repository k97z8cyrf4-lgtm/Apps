import SwiftUI

/// Der native Feed. Bleibt im Hintergrund erhalten, damit die Scrollposition nicht verloren geht.
struct NativeFeedView: View {
    @ObservedObject var feed: NativeFeed
    let isActive: Bool
    let openPage: (String) -> Void
    let useWebsite: () -> Void

    @State private var story: StoryReel?

    var body: some View {
        ZStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if !feed.stories.isEmpty { storyRow }
                    ForEach(feed.list.visible) { post in
                        PostView(post: post, isActive: isActive && story == nil, openPage: openPage)
                    }
                    footer
                }
            }
            .refreshable { await feed.refresh() }

            if let story {
                StoryViewer(reel: story, feed: feed, isActive: isActive) { self.story = nil }
            }
        }
        .background(Color(.systemBackground))
        .task(id: isActive) { if isActive { await feed.loadIfNeeded() } }
        #if DEBUG
        .onAppear { if Demo.showsStory { story = feed.stories.first } }
        #endif
    }

    private var storyRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(feed.stories) { reel in
                    Button { story = reel } label: {
                        VStack(spacing: 5) {
                            RemoteImage(url: reel.avatarURL)
                                .frame(width: 62, height: 62)
                                .clipShape(Circle())
                                .padding(4)
                                .overlay(Circle().strokeBorder(
                                    reel.hasUnseen ? Color.orange : Color(.separator), lineWidth: 2
                                ))
                            Text(reel.username).font(.caption2).lineLimit(1).frame(width: 72)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Story von \(reel.username)")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder private var footer: some View {
        VStack(spacing: 12) {
            if feed.isLoading {
                ProgressView()
            } else if let error = feed.errorText {
                Text(error).multilineTextAlignment(.center)
                Button("Nochmal versuchen") { Task { await feed.refresh() } }
                    .buttonStyle(.borderedProminent)
                Button("Website-Feed nutzen", action: useWebsite)
            } else if feed.list.isFinished {
                Text("Das war alles. Du hast alles gesehen.").foregroundStyle(.secondary)
            } else {
                Text("\(feed.list.visible.count) Posts gesehen. Noch \(Limits.postsPerPage)?")
                    .foregroundStyle(.secondary)
                Button { Task { await feed.showMore() } } label: {
                    Text("Weiter").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .font(.subheadline)
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

private struct PostView: View {
    let post: Post
    let isActive: Bool
    let openPage: (String) -> Void

    @State private var page = 0
    @State private var showsWholeCaption = false

    /// Sehr hohe Bilder werden wie bei Instagram begrenzt.
    private var aspectRatio: Double { min(max(post.media[0].aspectRatio, 0.75), 1.91) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            media
            actions
            if !post.caption.isEmpty { caption }
            if let date = post.date {
                Text(date, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
            }
        }
        .padding(.bottom, 22)
    }

    private var header: some View {
        Button { openPage("/\(post.username)/") } label: {
            HStack(spacing: 10) {
                RemoteImage(url: post.avatarURL)
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                Text(post.username).font(.subheadline.weight(.semibold))
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .accessibilityLabel("Profil von \(post.username)")
    }

    @ViewBuilder private var media: some View {
        if post.media.count == 1 {
            MediaTile(item: post.media[0], isActive: isActive)
                .frame(maxWidth: .infinity)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .clipped()
        } else {
            TabView(selection: $page) {
                ForEach(Array(post.media.enumerated()), id: \.offset) { index, item in
                    MediaTile(item: item, isActive: isActive && page == index).clipped().tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                Text("\(page + 1)/\(post.media.count)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(12)
            }
        }
    }

    /// Liken und Kommentieren läuft über die Website, die native Ansicht liest nur.
    private var actions: some View {
        Button { openPage("/p/\(post.code)/") } label: {
            HStack(spacing: 18) {
                Label(count(post.likeCount), systemImage: "heart")
                Label(count(post.commentCount), systemImage: "bubble.right")
                Spacer()
                Text("Öffnen").foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .accessibilityLabel("Post öffnen, um zu liken oder zu kommentieren")
    }

    private var caption: some View {
        (Text(post.username).fontWeight(.semibold) + Text(" ") + Text(post.caption))
            .font(.subheadline)
            .lineLimit(showsWholeCaption ? nil : 3)
            .padding(.horizontal, 14)
            .onTapGesture { showsWholeCaption.toggle() }
    }

    private func count(_ value: Int?) -> String {
        // Manche Accounts verbergen ihre Likes, dann fehlt die Zahl.
        value.map { $0.formatted(.number.notation(.compactName)) } ?? "–"
    }
}
