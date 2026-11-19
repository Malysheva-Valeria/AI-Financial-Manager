import XCTest
@testable import Pet_IOS_Project

/// Answers each summary request only when the test releases it, to reorder responses.
final class GatedStatsProvider: StatsProviding {
    var pending: [(start: Date, resume: (SpendingSummary) -> Void)] = []

    func summary(start: Date, end: Date) async throws -> SpendingSummary {
        await withCheckedContinuation { cont in
            pending.append((start, { cont.resume(returning: $0) }))
        }
    }

    func budgetHistory() async throws -> [BudgetHistoryItem] { [] }
}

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

    // MARK: - Month switch indicator (run 4)

    private func summary(expense: Double) -> SpendingSummary {
        SpendingSummary(totalIncome: 0, totalExpense: expense, net: -expense, needs: expense, wants: 0, savings: 0, daily: [])
    }

    /// Fails the test (instead of crashing the whole run on `pending[i]` out of range) if the
    /// request never arrived, e.g. on a slow CI machine.
    private func waitForPending(_ provider: GatedStatsProvider, count: Int,
                                file: StaticString = #filePath, line: UInt = #line) async -> Bool {
        for _ in 0..<2000 where provider.pending.count < count { await Task.yield() }
        guard provider.pending.count >= count else {
            XCTFail("expected \(count) pending request(s), got \(provider.pending.count)", file: file, line: line)
            return false
        }
        return true
    }

    func test_monthSwitch_showsIndicator_untilAnswerArrives() async {
        let provider = GatedStatsProvider()
        let vm = StatsViewModel(provider: provider, now: date(2026, 9, 15), calendar: calendar)

        let task = Task { await vm.previousMonth() }
        guard await waitForPending(provider, count: 1) else { return }
        XCTAssertTrue(vm.isLoadingMonth)

        provider.pending[0].resume(summary(expense: 10))
        await task.value
        XCTAssertFalse(vm.isLoadingMonth)
        XCTAssertEqual(vm.summary?.totalExpense, 10)
    }

    func test_fastSwitching_dropsTheAnswerForAMonthAlreadyLeft() async {
        let provider = GatedStatsProvider()
        let vm = StatsViewModel(provider: provider, now: date(2026, 9, 15), calendar: calendar)

        let toAugust = Task { await vm.previousMonth() }
        guard await waitForPending(provider, count: 1) else { return }
        let toJuly = Task { await vm.previousMonth() }
        guard await waitForPending(provider, count: 2) else { return }

        provider.pending[1].resume(summary(expense: 700))   // July answers first
        await toJuly.value
        provider.pending[0].resume(summary(expense: 800))   // late August answer
        await toAugust.value

        XCTAssertEqual(vm.month, date(2026, 7, 1))
        XCTAssertEqual(vm.summary?.totalExpense, 700)
        XCTAssertFalse(vm.isLoadingMonth)
    }

}
