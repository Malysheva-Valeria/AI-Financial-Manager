import Foundation

protocol TransactionRepositoryProtocol {
    /// `category`: only this 50/30/20 group; nil for every transaction.
    func fetch(startDate: Date?, endDate: Date?, category: BudgetCategory?, page: Int, pageSize: Int) async throws -> [Transaction]
    /// Every attempt to save the same transaction must carry the same `idempotencyKey`.
    func create(_ transaction: Transaction, idempotencyKey: String?) async throws -> Transaction
    func update(_ transaction: Transaction) async throws -> Transaction
    func delete(id: String) async throws
    func syncMonobank() async throws -> Int
}

extension TransactionRepositoryProtocol {
    func fetch(startDate: Date?, endDate: Date?, page: Int, pageSize: Int) async throws -> [Transaction] {
        try await fetch(startDate: startDate, endDate: endDate, category: nil, page: page, pageSize: pageSize)
    }
}
