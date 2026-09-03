//
//  FetchTransactionsUseCase.swift
//  Pet-IOS-Project
//
//  Use Case: Fetch User Transactions
//

import Foundation

class FetchTransactionsUseCase {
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
    
    /// Fetch current month transactions
    func executeForCurrentMonth() async throws -> [Transaction] {
        let calendar = Calendar.current
        let now = Date()
        
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let endOfMonth = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: startOfMonth)!
        
        return try await execute(startDate: startOfMonth, endDate: endOfMonth)
    }
}
