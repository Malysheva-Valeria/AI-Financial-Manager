//
//  FetchTransactionsUseCase.swift
//  Pet-IOS-Project
//
//  Use Case: Fetch User Transactions
//

import Foundation

class FetchTransactionsUseCase {
    private let transactionEndpoint = TransactionEndpoint()
    
    /// Fetch transactions with optional date filter
    func execute(
        startDate: Date? = nil,
        endDate: Date? = nil,
        page: Int = 1,
        pageSize: Int = 50
    ) async throws -> [Transaction] {
        // Call API
        let response = try await transactionEndpoint.getTransactions(
            page: page,
            pageSize: pageSize,
            startDate: startDate,
            endDate: endDate
        )
        
        // Backend returns field "items" (not "transactions")
        let transactions = response.items.compactMap { $0.toDomain() }
        
        return transactions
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
