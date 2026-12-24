import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: WebViewStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmLogout = false

    var body: some View {
        VStack(spacing: 0) {
            InstaWebView(webView: store.webView)
                .overlay(alignment: .top) { ProgressLine(progress: store.progress) }
            GlassBar(confirmLogout: $confirmLogout)
        }
        .background(backdrop.ignoresSafeArea())
        .overlay(alignment: .top) {
            if let notice = store.notice {
                ToastView(text: notice)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { store.notice = nil }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: store.notice)
        .task(id: store.notice) {
            guard store.notice != nil else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            store.notice = nil
        }
        .onChange(of: scenePhase) { phase in
            store.setActive(phase == .active)
        }
        .confirmationDialog("Abmelden?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Abmelden & Daten löschen", role: .destructive) { store.logout() }
        } message: {
            Text("Du musst dich danach neu bei Instagram anmelden. Dein Tageslimit bleibt bestehen.")
        }
    }

    /// Dunkler Hintergrund mit leichtem Türkis-Schimmer hinter der Glasleiste.
    private var backdrop: some View {
        ZStack(alignment: .bottom) {
            Color.black
            LinearGradient(
                colors: [.clear, Color(red: 0.03, green: 0.22, blue: 0.2).opacity(0.9)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 160)
        }
    }
}

private struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .glassRounded(20)
            .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
            .padding(.horizontal, 20)
    }
}
