import SwiftUI

@main
struct FreundesfeedApp: App {
    @StateObject private var tracker = UsageTracker()
    @StateObject private var store = WebViewStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(tracker)
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onAppear { store.tracker = tracker }
        }
    }
}
