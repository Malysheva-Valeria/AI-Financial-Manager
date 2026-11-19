// Create transaction use case.

import Foundation

class CreateTransactionUseCase {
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

    /// Execute transaction creation
    func execute(
        type: TransactionType,
        amount: Money,
        source: TransactionSource,
        category: BudgetCategory,
        description: String?,
        subcategory: String? = nil,
        transactionDate: Date = Date(),
        idempotencyKey: String? = nil
    ) async throws -> Transaction {
        // Validate amount
        guard amount.isPositive else {
            throw ValidationError.emptyField
        }

        // Create transaction entity (userId is resolved by backend from the JWT token)
        let transaction = Transaction(
            userId: "",
            type: type,
            amount: amount,
            source: source,
            category: category,
            description: description,
            subcategory: subcategory,
            transactionDate: transactionDate
        )

        return try await transactionRepository.create(transaction, idempotencyKey: idempotencyKey)
    }
}
