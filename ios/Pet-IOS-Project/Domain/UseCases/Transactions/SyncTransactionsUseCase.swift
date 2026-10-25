//
//  SyncTransactionsUseCase.swift
//  Pet-IOS-Project

import Foundation

class SyncTransactionsUseCase {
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

    /// Triggers a manual Monobank sync on the backend.
    /// Returns the number of newly imported transactions.
    func execute() async throws -> Int {
        try await transactionRepository.syncMonobank()
    }
}
