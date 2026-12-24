import SwiftUI

struct RootView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var usage: UsageTimer

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            ZStack {
                WebView(browser: browser)
                if let error = browser.errorText { errorView(error) }
                if browser.showsLock {
                    LockView { browser.open(RouteGuard.inboxPath) }
                }
            }
            .overlay(alignment: .bottom) { notice }
            Divider()
            tabBar
        }
        .background(Color(.systemBackground))
        // Die Tastatur soll die Leiste verdecken, nicht nach oben schieben.
        .ignoresSafeArea(.keyboard)
    }

    // MARK: Oben

    private var topBar: some View {
        HStack {
            Button { browser.goBack() } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 36)
            }
            .disabled(!browser.canGoBack || browser.showsLock)
            .accessibilityLabel("Zurück")

            Spacer()
            remaining
            Spacer()

            Menu {
                Button("Neu laden", systemImage: "arrow.clockwise") { browser.reload() }
                Button("Diagnose kopieren", systemImage: "doc.on.clipboard") { browser.copyDiagnosis() }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 36)
            }
            .accessibilityLabel("Mehr")
        }
        .padding(.horizontal, 4)
    }

    private var remaining: some View {
        let seconds = usage.remainingSeconds
        let text = String(format: "%d:%02d", seconds / 60, seconds % 60)
        return Label(usage.isLocked ? "Bis Mitternacht zu" : text, systemImage: "hourglass")
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(seconds <= 120 ? Color.red : Color.secondary)
            .accessibilityLabel(usage.isLocked ? "Zeitlimit erreicht" : "Noch \(seconds / 60) Minuten")
    }

    // MARK: Unten

    private var tabBar: some View {
        HStack(spacing: 0) {
            tab("Feed", "house", selected: path == "/") { browser.open(RouteGuard.homePath) }
            tab("Suche", "magnifyingglass", selected: path.hasPrefix("/explore")) {
                browser.open(RouteGuard.searchPath)
            }
            tab("Posten", "plus.app", selected: false) { browser.createPost() }
            tab("Nachrichten", "paperplane", selected: path.hasPrefix("/direct"), lockable: false) {
                browser.open(RouteGuard.inboxPath)
            }
            tab("Profil", "person.crop.circle", selected: isOwnProfile) { browser.openProfile() }
        }
        .padding(.top, 6)
    }

    private var path: String { browser.url?.path ?? "" }

    private var isOwnProfile: Bool {
        guard let own = browser.profilePath else { return false }
        return path == own || path + "/" == own
    }

    private func tab(
        _ title: String,
        _ icon: String,
        selected: Bool,
        lockable: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .symbolVariant(selected ? .fill : .none)
                    .font(.system(size: 21))
                    .frame(height: 24)
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? Color.primary : Color.secondary)
        .disabled(lockable && usage.isLocked)
        .opacity(lockable && usage.isLocked ? 0.35 : 1)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Hinweise

    @ViewBuilder private var notice: some View {
        if let text = browser.notice {
            Text(text)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(12)
        }
    }

    private func errorView(_ text: String) -> some View {
        ContentUnavailableView {
            Label("Seite nicht geladen", systemImage: "wifi.slash")
        } description: {
            Text(text)
        } actions: {
            Button("Nochmal versuchen") { browser.reload() }
        }
        .background(Color(.systemBackground))
    }
}
