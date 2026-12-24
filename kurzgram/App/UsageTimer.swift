import Combine
import Foundation

/// Zählt die Zeit, in der die App offen ist und Inhalte zeigt.
@MainActor
final class UsageTimer: ObservableObject {
    @Published private(set) var remainingSeconds: Int = 0
    @Published private(set) var isLocked = false

    /// Liefert, ob die aktuelle Seite auf das Limit zählt.
    var shouldCount: () -> Bool = { false }

    private let store = UsageStore()
    private var ledger: UsageLedger
    private var timer: Timer?
    private var lastTick: TimeInterval = 0
    private var ticksSinceDurableSave = 0

    init() {
        ledger = store.load() ?? UsageLedger(now: Date())
        ledger.roll(to: Date())
        publish()
    }

    func start() {
        guard timer == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        ledger.roll(to: Date())
        publish()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // .common, damit die Zeit auch während des Scrollens weiterläuft.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        guard timer != nil else { return }
        tick()
        timer?.invalidate()
        timer = nil
        store.save(ledger, durable: true)
    }

    private func tick() {
        // Laufzeit des Geräts statt Uhrzeit: Umstellen der Uhr verändert die Messung nicht.
        let uptime = ProcessInfo.processInfo.systemUptime
        let elapsed = min(max(0, uptime - lastTick), 5)
        lastTick = uptime

        ledger.roll(to: Date())
        if !ledger.isLocked(limit: Limits.dailySeconds), shouldCount() {
            ledger.add(elapsed)
            ticksSinceDurableSave += 1
            let durable = ticksSinceDurableSave >= 5 || ledger.isLocked(limit: Limits.dailySeconds)
            if durable { ticksSinceDurableSave = 0 }
            store.save(ledger, durable: durable)
        }
        publish()
    }

    private func publish() {
        let remaining = Int(ledger.remaining(limit: Limits.dailySeconds).rounded(.up))
        let locked = ledger.isLocked(limit: Limits.dailySeconds)
        if remaining != remainingSeconds { remainingSeconds = remaining }
        if locked != isLocked { isLocked = locked }
    }
}
