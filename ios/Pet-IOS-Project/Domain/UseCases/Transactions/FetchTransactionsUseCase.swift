//
//  FetchTransactionsUseCase.swift
//  Pet-IOS-Project
//
//  Use Case: Fetch User Transactions
//

import Foundation

class FetchTransactionsUseCase {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let transactionRepository: TransactionRepositoryProtocol

    init() {
        self.transactionRepository = TransactionRepository()
    }

    init(transactionRepository: TransactionRepositoryProtocol) {
        self.transactionRepository = transactionRepository
    }

    /// Fetch transactions with optional date filter
    func execute(
        startDate: Date? = nil,
        endDate: Date? = nil,
        page: Int = 1,
        pageSize: Int = 50
    ) async throws -> [Transaction] {
        try await transactionRepository.fetch(startDate: startDate, endDate: endDate, page: page, pageSize: pageSize)
    }
    
    /// Page size used when walking the whole history (the API caps per_page at 100).
    static let fullPageSize = 100
    /// Safety cap: 30 pages × 100 = 3000 transactions.
    static let maxPages = 30

    /// Every transaction in the (optional) date range, page by page.
    func executeAll(startDate: Date? = nil, endDate: Date? = nil) async throws -> [Transaction] {
        var all: [Transaction] = []
        for page in 1...Self.maxPages {
            let batch = try await execute(startDate: startDate, endDate: endDate, page: page, pageSize: Self.fullPageSize)
            all += batch
            if batch.count < Self.fullPageSize { break }
        }
        return all
    }

    /// First and last calendar day of the month containing `now`, in the user's calendar.
    /// Both are sent as YYYY-MM-DD and the API treats them as inclusive.
    static func monthBounds(for now: Date, calendar: Calendar) -> (first: Date, last: Date)? {
        guard let month = calendar.dateInterval(of: .month, for: now),
              let last = calendar.date(byAdding: .day, value: -1, to: month.end) else { return nil }
        return (month.start, last)
    }

    /// Transactions dated in the current calendar month of the user, filtered by the API
    /// (start_date/end_date, both inclusive). No second filter on the device.
    func executeForCurrentMonth(now: Date = Date(), calendar: Calendar = .current) async throws -> [Transaction] {
        guard let bounds = Self.monthBounds(for: now, calendar: calendar) else { return [] }
        return try await executeAll(startDate: bounds.first, endDate: bounds.last)
    }
}
