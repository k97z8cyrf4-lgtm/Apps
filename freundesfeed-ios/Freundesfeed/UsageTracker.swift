import Foundation

enum TickEvent: Equatable {
    case none
    /// Restzeit ist gerade unter die Warnschwelle gefallen.
    case warning
    /// Tageslimit ist gerade erreicht worden.
    case exhausted
}

/// Zählt die „Entdecken“-Zeit pro Tag und speichert sie dauerhaft.
final class UsageTracker: ObservableObject {
    /// Tageslimit fürs selbst Scrollen.
    static let dailyLimit: TimeInterval = 15 * 60
    static let warningThreshold: TimeInterval = 2 * 60
    /// Größere Sprünge (App war im Hintergrund, Timer hing) werden gekappt.
    static let maxTickDelta: TimeInterval = 5

    @Published private(set) var usedToday: TimeInterval

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let now: () -> Date
    private var dayKey: String

    private enum Keys {
        static let used = "usage.usedToday"
        static let day = "usage.dayKey"
    }

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current, now: @escaping () -> Date = { Date() }) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        self.usedToday = min(max(0, defaults.double(forKey: Keys.used)), Self.dailyLimit)
        self.dayKey = defaults.string(forKey: Keys.day) ?? Self.key(for: now(), calendar: calendar)
        rollOverIfNeeded()
    }

    var remaining: TimeInterval { max(0, Self.dailyLimit - usedToday) }
    var isExhausted: Bool { remaining <= 0 }

    /// Bucht `delta` Sekunden, wenn gerade gezählt werden soll.
    @discardableResult
    func tick(delta: TimeInterval, countable: Bool) -> TickEvent {
        rollOverIfNeeded()
        guard countable, delta > 0, !isExhausted else { return .none }

        let before = remaining
        usedToday = min(Self.dailyLimit, usedToday + min(delta, Self.maxTickDelta))
        save()

        if isExhausted { return .exhausted }
        if before > Self.warningThreshold && remaining <= Self.warningThreshold { return .warning }
        return .none
    }

    /// Setzt um 0:00 Uhr zurück. Wird die Uhr zurückgestellt, bleibt der gespeicherte Tag gültig.
    func rollOverIfNeeded() {
        let today = Self.key(for: now(), calendar: calendar)
        guard today > dayKey else { return }
        dayKey = today
        usedToday = 0
        save()
    }

    private func save() {
        defaults.set(usedToday, forKey: Keys.used)
        defaults.set(dayKey, forKey: Keys.day)
    }

    /// `yyyy-MM-dd` – lexikografisch vergleichbar.
    static func key(for date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
