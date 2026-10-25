//
//  TransactionRepositoryProtocol.swift
//  Pet-IOS-Project
//

import Foundation

protocol TransactionRepositoryProtocol {
    func fetch(startDate: Date?, endDate: Date?, page: Int, pageSize: Int) async throws -> [Transaction]
    /// Every attempt to save the same transaction must carry the same `idempotencyKey`.
    func create(_ transaction: Transaction, idempotencyKey: String?) async throws -> Transaction
    func update(_ transaction: Transaction) async throws -> Transaction
    func delete(id: String) async throws
    func syncMonobank() async throws -> Int
}
