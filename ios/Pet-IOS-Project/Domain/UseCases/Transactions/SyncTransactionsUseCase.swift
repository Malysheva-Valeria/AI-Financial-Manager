//
//  SyncTransactionsUseCase.swift
//  Pet-IOS-Project

import Foundation

class SyncTransactionsUseCase {
    private let transactionRepository: TransactionRepositoryProtocol

    init() {
        self.transactionRepository = TransactionRepository()
    }

    init(transactionRepository: TransactionRepositoryProtocol) {
        self.transactionRepository = transactionRepository
    }

    /// Triggers a manual Monobank sync on the backend.
    /// Returns the number of newly imported transactions.
    func execute() async throws -> Int {
        try await transactionRepository.syncMonobank()
    }
}
