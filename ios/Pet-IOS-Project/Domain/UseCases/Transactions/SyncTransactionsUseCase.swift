//
//  SyncTransactionsUseCase.swift
//  Pet-IOS-Project

import Foundation

class SyncTransactionsUseCase {
    private let endpoint = TransactionEndpoint()

    /// Triggers a manual Monobank sync on the backend.
    /// Returns the number of newly imported transactions.
    func execute() async throws -> Int {
        let response = try await endpoint.syncMonobankTransactions()
        return response.synced
    }
}
