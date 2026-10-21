//
//  StatsViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class StatsViewModel: ObservableObject {
    @Published private(set) var month: Date
    @Published var summary: SpendingSummary?
    @Published var history: [BudgetHistoryItem] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let provider: StatsProviding
    private let calendar: Calendar

    convenience init() {
        self.init(provider: StatsEndpoint())
    }

    init(provider: StatsProviding, now: Date = Date(), calendar: Calendar = .current) {
        self.provider = provider
        self.calendar = calendar
        self.month = Self.startOfMonth(now, calendar)
    }

    private static func startOfMonth(_ date: Date, _ calendar: Calendar) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private var currentMonth: Date { Self.startOfMonth(Date(), calendar) }

    var canGoForward: Bool { month < currentMonth }

    var monthEnd: Date {
        calendar.date(byAdding: DateComponents(month: 1, day: -1), to: month) ?? month
    }

    var hasData: Bool {
        guard let summary else { return false }
        return summary.totalExpense > 0 || summary.totalIncome > 0
    }

    func previousMonth() async { await shift(by: -1) }

    func nextMonth() async {
        guard canGoForward else { return }
        await shift(by: 1)
    }

    private func shift(by months: Int) async {
        month = calendar.date(byAdding: .month, value: months, to: month) ?? month
        await loadSummary()
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        async let history: Void = loadHistory()
        async let summary: Void = loadSummary()
        _ = await (history, summary)
        isLoading = false
    }

    private func loadSummary() async {
        errorMessage = nil
        do {
            summary = try await provider.summary(start: month, end: monthEnd)
        } catch {
            summary = nil
            errorMessage = error.localizedDescription
        }
    }

    private func loadHistory() async {
        do {
            history = try await provider.budgetHistory()
        } catch {
            // History is secondary; the summary error (if any) is what the user needs to see.
            history = []
        }
    }
}
