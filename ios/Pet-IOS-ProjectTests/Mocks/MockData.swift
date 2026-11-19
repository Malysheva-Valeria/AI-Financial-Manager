// Shared test fixtures.

import Foundation
@testable import Pet_IOS_Project

enum MockData {
    static func transaction(
        id: String = "1",
        userId: String = "42",
        type: TransactionType = .expense,
        amount: Decimal = 100,
        currency: String = "UAH",
        source: TransactionSource = .manual,
        category: BudgetCategory = .wants,
        description: String? = "Coffee",
        subcategory: String? = nil
    ) -> Transaction {
        Transaction(
            id: id,
            userId: userId,
            type: type,
            amount: Money(amount: amount, currency: currency),
            source: source,
            category: category,
            description: description,
            subcategory: subcategory
        )
    }

    static func transactionDTO(
        id: String = "1",
        userId: String = "42",
        type: String = "EXPENSE",
        amount: Decimal = 100,
        currency: String = "UAH",
        source: String = "MANUAL",
        category: String = "WANTS",
        description: String? = "Coffee",
        subcategory: String? = nil,
        transactionDate: String = "2026-01-15T00:00:00Z",
        isAiCategorized: Bool = false
    ) -> TransactionDTO {
        TransactionDTO(
            id: id,
            userId: userId,
            type: type,
            amount: amount,
            currency: currency,
            source: source,
            category: category,
            description: description,
            subcategory: subcategory,
            transactionDate: transactionDate,
            monobankTransactionId: nil,
            isDeleted: false,
            createdAt: "2026-01-15T00:00:00Z",
            updatedAt: "2026-01-15T00:00:00Z",
            isAiCategorized: isAiCategorized,
            paymentMethod: nil
        )
    }
}
