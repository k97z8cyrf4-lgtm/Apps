import Foundation

/// Verbrauchte Zeit für einen Kalendertag.
struct UsageLedger: Codable, Equatable {
    /// Tag als Zahl, z. B. 20261224.
    private(set) var day: Int
    private(set) var usedSeconds: Double

    init(day: Int, usedSeconds: Double = 0) {
        self.day = day
        self.usedSeconds = usedSeconds
    }

    init(now: Date, calendar: Calendar = .current) {
        self.init(day: Self.dayNumber(now, calendar: calendar))
    }

    /// Beginnt um Mitternacht neu. Eine zurückgestellte Uhr setzt nichts zurück.
    mutating func roll(to now: Date, calendar: Calendar = .current) {
        let today = Self.dayNumber(now, calendar: calendar)
        if today > day {
            day = today
            usedSeconds = 0
        }
    }

    mutating func add(_ seconds: Double) {
        guard seconds > 0 else { return }
        usedSeconds += seconds
    }

    func remaining(limit: Double) -> Double { max(0, limit - usedSeconds) }

    func isLocked(limit: Double) -> Bool { usedSeconds >= limit }

    /// Der strengere von zwei Ständen: der spätere Tag, bei gleichem Tag die größere Zeit.
    static func stricter(_ a: UsageLedger?, _ b: UsageLedger?) -> UsageLedger? {
        guard let a else { return b }
        guard let b else { return a }
        if a.day != b.day { return a.day > b.day ? a : b }
        return a.usedSeconds >= b.usedSeconds ? a : b
    }

    static func dayNumber(_ date: Date, calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }
}
