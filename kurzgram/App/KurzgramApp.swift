import SwiftUI

@main
struct KurzgramApp: App {
    @StateObject private var usage: UsageTimer
    @StateObject private var browser: Browser
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let usage = UsageTimer()
        _usage = StateObject(wrappedValue: usage)
        _browser = StateObject(wrappedValue: Browser(usage: usage))
    }

    var body: some Scene {
        WindowGroup {
            RootView(browser: browser, usage: usage)
                .onAppear {
                    usage.start()
                    browser.openStartPage()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { usage.start() } else { usage.stop() }
                }
        }
    }
}
