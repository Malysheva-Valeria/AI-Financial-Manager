//
//  WidgetSnapshotStoreTests.swift
//  Pet-IOS-ProjectTests
//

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

    func test_clear_removesSnapshot() {
        WidgetSnapshotStore.save(.placeholder, defaults: defaults)
        WidgetSnapshotStore.clear(defaults: defaults)
        XCTAssertNil(WidgetSnapshotStore.load(defaults: defaults))
    }
}
