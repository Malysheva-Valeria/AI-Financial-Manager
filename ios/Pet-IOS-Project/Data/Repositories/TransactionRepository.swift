//
//  TransactionRepository.swift
//  Pet-IOS-Project
//
//  Concrete TransactionRepositoryProtocol backed by TransactionEndpoint.
//

import Foundation

class TransactionRepository: TransactionRepositoryProtocol {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let endpoint: TransactionEndpointProtocol

    init() {
        self.endpoint = TransactionEndpoint()
    }

    init(endpoint: TransactionEndpointProtocol) {
        self.endpoint = endpoint
    }

    func fetch(startDate: Date?, endDate: Date?, page: Int, pageSize: Int) async throws -> [Transaction] {
        let response = try await endpoint.getTransactions(
            page: page,
            pageSize: pageSize,
            startDate: startDate,
            endDate: endDate
        )
        // Backend returns field "items" (not "transactions")
        return response.items.compactMap { $0.toDomain() }
    }

    func create(_ transaction: Transaction, idempotencyKey: String?) async throws -> Transaction {
        let dto = try await endpoint.createTransaction(transaction, idempotencyKey: idempotencyKey)
        guard let created = dto.toDomain() else {
            throw NetworkError.decodingError(NSError(domain: "TransactionRepository", code: 0))
        }
        return created
    }

    func update(_ transaction: Transaction) async throws -> Transaction {
        let dto = try await endpoint.updateTransaction(transaction)
        guard let updated = dto.toDomain() else {
            throw NetworkError.decodingError(NSError(domain: "TransactionRepository", code: 0))
        }
        return updated
    }

    func delete(id: String) async throws {
        try await endpoint.deleteTransaction(id: id)
    }

    func syncMonobank() async throws -> Int {
        let response = try await endpoint.syncMonobankTransactions()
        return response.synced
    }
}
