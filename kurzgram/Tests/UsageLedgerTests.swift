import XCTest

final class UsageLedgerTests: XCTestCase {
    private let limit = Limits.dailySeconds
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func testLocksExactlyAtFifteenMinutes() {
        XCTAssertEqual(limit, 900)
        var ledger = UsageLedger(now: date(12, 24, 10), calendar: calendar)
        for _ in 0..<899 { ledger.add(1) }
        XCTAssertFalse(ledger.isLocked(limit: limit))
        XCTAssertEqual(ledger.remaining(limit: limit), 1)
        ledger.add(1)
        XCTAssertTrue(ledger.isLocked(limit: limit))
        ledger.add(30)
        XCTAssertEqual(ledger.remaining(limit: limit), 0)
    }

    func testResetsAtLocalMidnight() {
        var ledger = UsageLedger(now: date(12, 31, 10), calendar: calendar)
        ledger.add(limit)
        ledger.roll(to: date(12, 31, 23, 59), calendar: calendar)
        XCTAssertTrue(ledger.isLocked(limit: limit))
        ledger.roll(to: date(12, 31, 24), calendar: calendar)
        XCTAssertFalse(ledger.isLocked(limit: limit))
        XCTAssertEqual(ledger.day, 20270101)
    }

    func testTurningClockBackDoesNotReset() {
        var ledger = UsageLedger(now: date(12, 24, 10), calendar: calendar)
        ledger.add(limit)
        ledger.roll(to: date(12, 1, 10), calendar: calendar)
        XCTAssertTrue(ledger.isLocked(limit: limit))
    }

    func testSurvivesRestart() throws {
        var ledger = UsageLedger(now: date(12, 24, 10), calendar: calendar)
        ledger.add(123)
        let copy = try JSONDecoder().decode(UsageLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(copy, ledger)
    }

    func testStricterStateWins() {
        let less = UsageLedger(day: 20261224, usedSeconds: 10)
        let more = UsageLedger(day: 20261224, usedSeconds: 900)
        let tomorrow = UsageLedger(day: 20261225, usedSeconds: 0)
        XCTAssertEqual(UsageLedger.stricter(less, more), more)
        XCTAssertEqual(UsageLedger.stricter(more, less), more)
        XCTAssertEqual(UsageLedger.stricter(more, tomorrow), tomorrow)
        XCTAssertEqual(UsageLedger.stricter(nil, more), more, "App neu installiert, Schlüsselbund weiß es noch")
        XCTAssertNil(UsageLedger.stricter(nil, nil))
    }

    func testNegativeTimeIsIgnored() {
        var ledger = UsageLedger(day: 20261224, usedSeconds: 10)
        ledger.add(-5)
        XCTAssertEqual(ledger.usedSeconds, 10)
    }
}
