import SwiftUI

/// Schwebende Leiste unten: Chats · Entdecken (mit Restzeit) · Mehr.
/// Beobachtet als einzige Ansicht den Tracker, damit der Countdown nicht die ganze App neu zeichnet.
struct GlassBar: View {
    @EnvironmentObject private var tracker: UsageTracker
    @EnvironmentObject private var store: WebViewStore
    @Binding var confirmLogout: Bool
    @Namespace private var selection

    private let height: CGFloat = 60

    var body: some View {
        GlassGroup(spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    tab(
                        title: "Chats",
                        subtitle: "unbegrenzt",
                        systemImage: "paperplane.fill",
                        selected: store.zone == .free,
                        tint: .teal
                    ) { store.openInbox() }

                    tab(
                        title: "Entdecken",
                        subtitle: exploreSubtitle,
                        systemImage: tracker.isExhausted ? "moon.zzz.fill" : "hourglass",
                        selected: store.zone == .limited,
                        tint: exploreTint
                    ) { store.openFeed() }
                    .disabled(tracker.isExhausted)
                }
                .padding(5)
                .frame(height: height)
                .glassCapsule(interactive: true)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: store.zone)

                Menu {
                    Button { store.reload() } label: {
                        Label("Neu laden", systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) { confirmLogout = true } label: {
                        Label("Abmelden & Daten löschen", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.85))
                        .frame(width: height, height: height)
                        .contentShape(Circle())
                }
                .glassCircle(interactive: true)
                .accessibilityLabel("Mehr")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func tab(
        title: String,
        subtitle: String,
        systemImage: String,
        selected: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .semibold))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(subtitle).font(.caption2.monospacedDigit()).opacity(0.8)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(selected ? tint : Color.primary.opacity(0.7))
            .background {
                if selected {
                    Capsule()
                        .fill(tint.opacity(0.2))
                        .matchedGeometryEffect(id: "selection", in: selection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var exploreSubtitle: String {
        if tracker.isExhausted { return "morgen wieder" }
        let seconds = Int(tracker.remaining.rounded(.up))
        return String(format: "%d:%02d übrig", seconds / 60, seconds % 60)
    }

    private var exploreTint: Color {
        if tracker.isExhausted { return .gray }
        return tracker.remaining <= UsageTracker.warningThreshold ? .red : .orange
    }
}

/// Dünner Ladebalken oben.
struct ProgressLine: View {
    @ObservedObject var progress: LoadProgress

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(Color.accentColor)
                .frame(width: max(12, geo.size.width * progress.value), height: 2.5)
        }
        .frame(height: 2.5)
        .opacity(progress.isLoading ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: progress.value)
        .animation(.easeOut(duration: 0.4), value: progress.isLoading)
        .allowsHitTesting(false)
    }
}
