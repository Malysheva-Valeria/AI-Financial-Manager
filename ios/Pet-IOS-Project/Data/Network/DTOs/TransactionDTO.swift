//
//  TransactionDTO.swift
//  Pet-IOS-Project
//
//  Transaction Data Transfer Objects (matches backend TransactionResponse / PaginatedTransactionResponse)
//

import Foundation

// MARK: - Transaction DTO

struct TransactionDTO: Codable {
    let id: String
    let userId: String
    let type: String
    let amount: Decimal
    let currency: String
    let source: String
    let category: String
    let description: String?
    let transactionDate: String?
    let monobankTransactionId: String?
    let isDeleted: Bool
    let createdAt: String
    let updatedAt: String
    let isAiCategorized: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case type
        case amount
        case currency
        case source
        case category
        case description
        case transactionDate = "transaction_date"
        case monobankTransactionId = "monobank_transaction_id"
        case isDeleted = "is_deleted"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case isAiCategorized = "is_ai_categorized"
    }

    func toDomain() -> Transaction? {
        // Backend returns int IDs as strings — use them directly (no UUID parsing needed)
        guard
            let transactionType = TransactionType(rawValue: type),
            let budgetCategory = BudgetCategory(rawValue: category),
            let transDate = parseDate(transactionDate),
            let created = parseDate(createdAt),
            let updated = parseDate(updatedAt)
        else { return nil }

        // Source: backend returns "MANUAL" / "MONOBANK"; fall back to .manual on unknown
        let transactionSource = TransactionSource(rawValue: source) ?? .manual

        return Transaction(
            id: id,
            userId: userId,
            type: transactionType,
            amount: Money(amount: amount, currency: currency),
            source: transactionSource,
            category: budgetCategory,
            description: description,
            transactionDate: transDate,
            monobankTransactionId: monobankTransactionId,
            isDeleted: isDeleted,
            createdAt: created,
            updatedAt: updated
        )
    }

    private func parseDate(_ string: String?) -> Date? {
        guard let string else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: string) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: string)
    }
}

// MARK: - Create Transaction Request

struct CreateTransactionRequest: Codable {
    let type: String
    let amount: Decimal
    let currency: String
    let source: String
    let category: String
    let description: String?
    let transactionDate: String?

    enum CodingKeys: String, CodingKey {
        case type
        case amount
        case currency
        case source
        case category
        case description
        case transactionDate = "transaction_date"
    }

    static func from(transaction: Transaction) -> CreateTransactionRequest {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return CreateTransactionRequest(
            type: transaction.type.rawValue,
            amount: transaction.amount.amount,
            currency: transaction.amount.currency,
            source: transaction.source.rawValue,
            category: transaction.category.rawValue,
            description: transaction.description,
            transactionDate: formatter.string(from: transaction.transactionDate)
        )
    }
}

// MARK: - Monobank Sync Response
// Backend: { "synced": N, "skipped": M }

struct MonobankSyncResponse: Codable {
    let synced: Int
    let skipped: Int
}

// MARK: - Transaction List Response
// Backend: { "items": [...], "total": N, "page": 1, "per_page": 20, "total_pages": 5 }

struct TransactionListResponse: Codable {
    let items: [TransactionDTO]
    let total: Int
    let page: Int
    let perPage: Int
    let totalPages: Int

    enum CodingKeys: String, CodingKey {
        case items
        case total
        case page
        case perPage = "per_page"
        case totalPages = "total_pages"
    }
}
