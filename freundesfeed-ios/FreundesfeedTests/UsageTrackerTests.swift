import XCTest
@testable import Freundesfeed

final class UsageTrackerTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var calendar: Calendar!
    private var now = Date(timeIntervalSince1970: 1_766_217_600) // 20.12.2025, 09:00 MEZ

    override func setUp() {
        super.setUp()
        suiteName = "UsageTrackerTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeTracker() -> UsageTracker {
        UsageTracker(defaults: defaults, calendar: calendar, now: { [unowned self] in self.now })
    }

    /// Tickt in 1-Sekunden-Schritten und sammelt die Ereignisse.
    private func run(_ tracker: UsageTracker, seconds: Int) -> [TickEvent] {
        (0..<seconds).map { _ in tracker.tick(delta: 1, countable: true) }.filter { $0 != TickEvent.none }
    }

    func testCountsOnlyWhenCountable() {
        let tracker = makeTracker()
        tracker.tick(delta: 1, countable: false)
        XCTAssertEqual(tracker.usedToday, 0)
        tracker.tick(delta: 1, countable: true)
        XCTAssertEqual(tracker.usedToday, 1)
    }

    func testLargeJumpsAreCapped() {
        let tracker = makeTracker()
        tracker.tick(delta: 600, countable: true)
        XCTAssertEqual(tracker.usedToday, UsageTracker.maxTickDelta)
    }

    func testWarningThenExhausted() {
        let tracker = makeTracker()
        let events = run(tracker, seconds: Int(UsageTracker.dailyLimit) + 30)
        XCTAssertEqual(events, [.warning, .exhausted])
        XCTAssertTrue(tracker.isExhausted)
        XCTAssertEqual(tracker.remaining, 0)
        XCTAssertEqual(tracker.usedToday, UsageTracker.dailyLimit)
    }

    func testResetsAtMidnight() {
        let tracker = makeTracker()
        _ = run(tracker, seconds: Int(UsageTracker.dailyLimit))
        XCTAssertTrue(tracker.isExhausted)

        now = now.addingTimeInterval(14 * 3600) // 23:00
        tracker.tick(delta: 1, countable: false)
        XCTAssertTrue(tracker.isExhausted)

        now = now.addingTimeInterval(3600) // 0:00 am nächsten Tag
        tracker.tick(delta: 1, countable: false)
        XCTAssertFalse(tracker.isExhausted)
        XCTAssertEqual(tracker.usedToday, 0)
    }

    func testTurningClockBackDoesNotReset() {
        let tracker = makeTracker()
        _ = run(tracker, seconds: Int(UsageTracker.dailyLimit))
        now = now.addingTimeInterval(-3 * 86_400)
        tracker.tick(delta: 1, countable: false)
        XCTAssertTrue(tracker.isExhausted)
    }

    func testPersistsAcrossLaunches() {
        let first = makeTracker()
        _ = run(first, seconds: 90)
        let second = makeTracker()
        XCTAssertEqual(second.usedToday, 90)

        now = now.addingTimeInterval(86_400)
        let nextDay = makeTracker()
        XCTAssertEqual(nextDay.usedToday, 0)
    }
}
