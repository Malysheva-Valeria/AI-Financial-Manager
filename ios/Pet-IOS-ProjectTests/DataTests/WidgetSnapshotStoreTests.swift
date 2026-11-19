import XCTest
@testable import Pet_IOS_Project

final class WidgetSnapshotStoreTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "WidgetSnapshotStoreTests")!
        defaults.removePersistentDomain(forName: "WidgetSnapshotStoreTests")
    }

    func test_saveThenLoad_roundTrips() {
        let snapshot = WidgetSnapshot(
            dailyAllowance: 500, currency: "UAH", daysLeft: 10, remainingPool: 5000,
            goalName: "Trip", goalProgress: 0.25, updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        WidgetSnapshotStore.save(snapshot, defaults: defaults)
        XCTAssertEqual(WidgetSnapshotStore.load(defaults: defaults), snapshot)
    }

    func test_load_withoutData_returnsNil() {
        XCTAssertNil(WidgetSnapshotStore.load(defaults: defaults))
    }

    // MARK: - Outdated snapshot

    private func snapshot(updatedAt: Date) -> WidgetSnapshot {
        WidgetSnapshot(dailyAllowance: 500, currency: "UAH", daysLeft: 10, remainingPool: 5000,
                       goalName: nil, goalProgress: nil, updatedAt: updatedAt)
    }

    func test_snapshotFromToday_isCurrent_yesterdays_isNot() {
        let kyiv = WidgetSnapshot.serverCalendar
        let morning = kyiv.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 9))!
        let evening = kyiv.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 23, minute: 50))!
        let nextDay = kyiv.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 0, minute: 10))!

        XCTAssertTrue(snapshot(updatedAt: morning).isCurrent(at: evening))
        XCTAssertFalse(snapshot(updatedAt: evening).isCurrent(at: nextDay), "1 December must not show November's daily limit")
    }

    func test_snapshotExpires_atKyivMidnight() {
        let kyiv = WidgetSnapshot.serverCalendar
        let evening = kyiv.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 21))!
        let midnight = kyiv.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        XCTAssertEqual(snapshot(updatedAt: evening).expiresAt(), midnight)
    }

    func test_dayBoundary_isKyivMidnight_whateverTheDeviceTimeZone() {
        // Fixed UTC instants that fall on different days in Kyiv.
        let utc = ISO8601DateFormatter()
        let lateEvening = utc.date(from: "2026-11-30T21:30:00Z")!
        let afterKyivMidnight = utc.date(from: "2026-11-30T22:30:00Z")!

        XCTAssertEqual(WidgetSnapshot.serverCalendar.timeZone.identifier, "Europe/Kyiv")
        XCTAssertFalse(snapshot(updatedAt: lateEvening).isCurrent(at: afterKyivMidnight))
        XCTAssertEqual(snapshot(updatedAt: lateEvening).expiresAt(), utc.date(from: "2026-11-30T22:00:00Z")!)
    }

    func test_clear_removesSnapshot() {
        WidgetSnapshotStore.save(.placeholder, defaults: defaults)
        WidgetSnapshotStore.clear(defaults: defaults)
        XCTAssertNil(WidgetSnapshotStore.load(defaults: defaults))
    }
}
