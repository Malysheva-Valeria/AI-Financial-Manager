//
//  StatsViewModelTests.swift
//  Pet-IOS-ProjectTests
//

import XCTest
@testable import Pet_IOS_Project

final class MockStatsProvider: StatsProviding {
    var summaryToReturn = SpendingSummary(
        totalIncome: 1000, totalExpense: 400, net: 600, needs: 300, wants: 100, savings: 0, daily: []
    )
    var summaryError: Error?
    var historyToReturn: [BudgetHistoryItem] = []
    var requestedRanges: [(Date, Date)] = []

    func summary(start: Date, end: Date) async throws -> SpendingSummary {
        requestedRanges.append((start, end))
        if let summaryError { throw summaryError }
        return summaryToReturn
    }

    func budgetHistory() async throws -> [BudgetHistoryItem] { historyToReturn }
}

@MainActor
final class StatsViewModelTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    func test_load_requestsWholeCurrentMonth() async {
        let provider = MockStatsProvider()
        let vm = StatsViewModel(provider: provider, now: date(2026, 9, 15), calendar: calendar)

        await vm.load()

        XCTAssertEqual(provider.requestedRanges.first?.0, date(2026, 9, 1))
        XCTAssertEqual(provider.requestedRanges.first?.1, date(2026, 9, 30))
        XCTAssertTrue(vm.hasData)
        XCTAssertNil(vm.errorMessage)
    }

    func test_previousMonth_reloadsSummaryForThatMonth() async {
        let provider = MockStatsProvider()
        let vm = StatsViewModel(provider: provider, now: date(2026, 9, 15), calendar: calendar)
        await vm.load()

        await vm.previousMonth()

        XCTAssertEqual(provider.requestedRanges.last?.0, date(2026, 8, 1))
        XCTAssertEqual(provider.requestedRanges.last?.1, date(2026, 8, 31))
        XCTAssertTrue(vm.canGoForward)
    }

    func test_nextMonth_isBlockedAtCurrentMonth() async {
        let provider = MockStatsProvider()
        let vm = StatsViewModel(provider: provider, now: Date(), calendar: .current)
        await vm.load()
        let before = provider.requestedRanges.count

        await vm.nextMonth()

        XCTAssertFalse(vm.canGoForward)
        XCTAssertEqual(provider.requestedRanges.count, before)
    }

    func test_summaryError_isSurfacedAndClearsData() async {
        let provider = MockStatsProvider()
        provider.summaryError = NetworkError.serverError
        let vm = StatsViewModel(provider: provider, now: date(2026, 9, 15), calendar: calendar)

        await vm.load()

        XCTAssertNotNil(vm.errorMessage)
        XCTAssertNil(vm.summary)
        XCTAssertFalse(vm.hasData)
    }

    func test_emptyMonth_hasNoData() async {
        let provider = MockStatsProvider()
        provider.summaryToReturn = SpendingSummary(totalIncome: 0, totalExpense: 0, net: 0, needs: 0, wants: 0, savings: 0, daily: [])
        let vm = StatsViewModel(provider: provider, now: date(2026, 9, 15), calendar: calendar)

        await vm.load()

        XCTAssertFalse(vm.hasData)
    }
}
