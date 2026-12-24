import SwiftUI

struct LockView: View {
    let openMessages: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "moon.zzz")
                .font(.system(size: 52))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Genug für heute")
                .font(.title2.bold())
            Text("Deine \(Int(Limits.dailySeconds / 60)) Minuten sind aufgebraucht. Um Mitternacht geht es weiter. Nachrichten bleiben offen.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button(action: openMessages) {
                Text("Zu den Nachrichten")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.top, 8)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
