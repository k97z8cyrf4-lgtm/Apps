import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var tracker: UsageTracker
    @EnvironmentObject private var store: WebViewStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var lastUptime = ProcessInfo.processInfo.systemUptime
    @State private var confirmLogout = false
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            InstaWebView(webView: store.webView)
            bottomBar
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) {
            if let notice = store.notice {
                ToastView(text: notice)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { store.notice = nil }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: store.notice)
        .task(id: store.notice) {
            guard store.notice != nil else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            store.notice = nil
        }
        .onReceive(ticker) { _ in tick() }
        .onChange(of: scenePhase) { _ in
            lastUptime = ProcessInfo.processInfo.systemUptime
        }
        .confirmationDialog("Abmelden?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Abmelden & Daten löschen", role: .destructive) { store.logout() }
        } message: {
            Text("Du musst dich danach neu bei Instagram anmelden. Dein Tageslimit bleibt bestehen.")
        }
    }

    // MARK: - Leiste unten

    private var bottomBar: some View {
        HStack(spacing: 0) {
            BarButton(
                title: "Nachrichten",
                subtitle: "unbegrenzt",
                systemImage: "paperplane.fill",
                highlighted: store.zone == .free,
                tint: .teal
            ) { store.openInbox() }

            BarButton(
                title: "Entdecken",
                subtitle: exploreSubtitle,
                systemImage: tracker.isExhausted ? "moon.zzz.fill" : "hourglass",
                highlighted: store.zone == .limited,
                tint: exploreTint
            ) { store.openFeed() }
            .disabled(tracker.isExhausted)

            Menu {
                Button { store.reload() } label: {
                    Label("Neu laden", systemImage: "arrow.clockwise")
                }
                Button(role: .destructive) { confirmLogout = true } label: {
                    Label("Abmelden & Daten löschen", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "ellipsis.circle").font(.system(size: 18, weight: .semibold))
                    Text("Mehr").font(.caption.weight(.semibold))
                    Text(" ").font(.caption2)
                }
                .frame(width: 72)
                .padding(.vertical, 4)
                .foregroundStyle(Color.secondary)
            }
        }
        .padding(.top, 6)
        .background(.bar)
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

    // MARK: - Zeitmessung

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let delta = now - lastUptime
        lastUptime = now

        let counting = scenePhase == .active && store.zone == .limited
        switch tracker.tick(delta: delta, countable: counting) {
        case .warning:
            store.notice = "Noch \(Int(UsageTracker.warningThreshold / 60)) Minuten Entdecken für heute."
        case .exhausted:
            store.limitReached()
        case .none:
            break
        }
    }
}

private struct BarButton: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let highlighted: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: systemImage).font(.system(size: 18, weight: .semibold))
                Text(title).font(.caption.weight(.semibold))
                Text(subtitle).font(.caption2.monospacedDigit()).opacity(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .foregroundStyle(highlighted ? tint : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
            .padding(.horizontal, 20)
    }
}
