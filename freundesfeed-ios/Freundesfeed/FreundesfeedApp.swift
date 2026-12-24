import AVFoundation
import SwiftUI

@main
struct FreundesfeedApp: App {
    // @State statt @StateObject: Die App selbst muss bei Änderungen nicht neu zeichnen,
    // das übernehmen die Ansichten, die die Objekte wirklich anzeigen.
    @State private var tracker: UsageTracker
    @State private var store: WebViewStore

    init() {
        // Ton auch im Lautlos-Modus abspielen – wie in Safari.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)

        let tracker = UsageTracker()
        let store = WebViewStore()
        store.tracker = tracker
        _tracker = State(initialValue: tracker)
        _store = State(initialValue: store)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(tracker)
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}
