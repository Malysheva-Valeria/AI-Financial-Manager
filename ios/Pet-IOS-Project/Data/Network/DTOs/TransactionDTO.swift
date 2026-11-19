// Transaction DTOs.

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
    let subcategory: String?
    let transactionDate: String?
    let monobankTransactionId: String?
    let isDeleted: Bool
    let createdAt: String
    let updatedAt: String
    let isAiCategorized: Bool
    let paymentMethod: String?

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case type
        case amount
        case currency
        case source
        case category
        case description
        case subcategory
        case transactionDate = "transaction_date"
        case monobankTransactionId = "monobank_transaction_id"
        case isDeleted = "is_deleted"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case isAiCategorized = "is_ai_categorized"
        case paymentMethod = "payment_method"
    }

    func toDomain() -> Transaction? {
        // IDs arrive as strings; a missing transaction_date falls back to created_at.
        guard
            let transactionType = TransactionType(rawValue: type),
            let budgetCategory = BudgetCategory(rawValue: category),
            let created = parseDate(createdAt),
            let updated = parseDate(updatedAt)
        else { return nil }
        let transDate = parseCalendarDate(transactionDate) ?? parseDate(transactionDate) ?? created

        // Source: backend returns "MANUAL" / "MONOBANK"; fall back to .manual on unknown.
        // A manual entry paid by card comes back as MANUAL + payment_method CARD.
        var transactionSource = TransactionSource(rawValue: source) ?? .manual
        if transactionSource == .manual, paymentMethod == "CARD" {
            transactionSource = .cardAuto
        }

        return Transaction(
            id: id,
            userId: userId,
            type: transactionType,
            amount: Money(amount: amount, currency: currency),
            source: transactionSource,
            category: budgetCategory,
            description: description,
            subcategory: subcategory,
            transactionDate: transDate,
            monobankTransactionId: monobankTransactionId,
            isDeleted: isDeleted,
            createdAt: created,
            updatedAt: updated,
            paymentMethod: paymentMethod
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

    /// The API sends `transaction_date` as a calendar date ("2026-10-24"), not an instant.
    /// It is read as local midnight so the transaction lands on the same day the user picked.
    private func parseCalendarDate(_ string: String?) -> Date? {
        guard let string else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar.current
        formatter.timeZone = Calendar.current.timeZone
        return formatter.date(from: string)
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
    /// nil is left out (an edit keeps the stored value); "" clears it.
    let subcategory: String?
    let transactionDate: String?
    /// nil is left out of the JSON: on an edit the API then keeps the stored value.
    let paymentMethod: String?

    enum CodingKeys: String, CodingKey {
        case type
        case amount
        case currency
        case source
        case category
        case description
        case subcategory
        case transactionDate = "transaction_date"
        case paymentMethod = "payment_method"
    }

    /// - Parameter forUpdate: PUT body; bank imports omit payment_method.
    static func from(transaction: Transaction, forUpdate: Bool = false) -> CreateTransactionRequest {
        // Calendar date in the local time zone, not UTC.
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar.current
        formatter.timeZone = Calendar.current.timeZone
        return CreateTransactionRequest(
            type: transaction.type.rawValue,
            amount: transaction.amount.amount,
            currency: transaction.amount.currency,
            // The card/cash picker is a payment method, not a source: sending CARD_AUTO made the
            // backend store a hand-entered card purchase as a MONOBANK import.
            source: transaction.source == .monobank ? TransactionSource.monobank.rawValue : TransactionSource.manual.rawValue,
            category: transaction.category.rawValue,
            description: transaction.description,
            subcategory: transaction.subcategory,
            transactionDate: formatter.string(from: transaction.transactionDate),
            paymentMethod: forUpdate && transaction.isBankImport ? nil : transaction.source.paymentMethod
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
