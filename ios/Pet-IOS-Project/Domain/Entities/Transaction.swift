//
//  Transaction.swift
//  Pet-IOS-Project
//
//  Domain Entity - Transaction (matches backend TransactionModel)
//

import Foundation

struct Transaction: Identifiable, Codable, Equatable {
    /// API limit for `description` (longer text is rejected with 422).
    static let maxDescriptionLength = 255

    /// The API's time zone: its "today" (and "not in the future" rule) is the Kyiv date.
    static let serverTimeZone = TimeZone(identifier: "Europe/Kyiv")!

    /// The last day a transaction may be dated, as a date in the user's calendar: Kyiv's today.
    /// The form sends the date as a calendar day of the user's calendar, so a phone ahead of Kyiv
    /// (Tokyo, 01:00) must not offer its own "today", which the API would reject as the future.
    static func latestAllowedDate(now: Date = Date(), calendar: Calendar = .current) -> Date {
        var kyiv = Calendar(identifier: .gregorian)
        kyiv.timeZone = serverTimeZone
        let day = kyiv.dateComponents([.year, .month, .day], from: now)
        var end = DateComponents(year: day.year, month: day.month, day: day.day, hour: 23, minute: 59, second: 59)
        end.calendar = calendar
        return calendar.date(from: end) ?? now
    }

    /// What lists show: the note, or the category when there is none. The API returns a
    /// missing note as null, older rows as "", so both fall back.
    var displayTitle: String {
        let note = description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return note.isEmpty ? category.displayName : note
    }

    // Backend uses int IDs serialized as strings (e.g. "42")
    let id: String
    let userId: String

    var type: TransactionType
    var amount: Money
    var source: TransactionSource
    var category: BudgetCategory
    var description: String?
    var transactionDate: Date
    var monobankSyncedAt: Date?
    var monobankTransactionId: String?
    var isDeleted: Bool
    let createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString,
        userId: String = "",
        type: TransactionType,
        amount: Money,
        source: TransactionSource,
        category: BudgetCategory,
        description: String? = nil,
        transactionDate: Date = Date(),
        monobankSyncedAt: Date? = nil,
        monobankTransactionId: String? = nil,
        isDeleted: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.userId = userId
        self.type = type
        self.amount = amount
        self.source = source
        self.category = category
        self.description = description
        self.transactionDate = transactionDate
        self.monobankSyncedAt = monobankSyncedAt
        self.monobankTransactionId = monobankTransactionId
        self.isDeleted = isDeleted
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    func isAutomatic() -> Bool { source == .monobank }
    func isManual() -> Bool { source == .cashManual || source == .manual }
    func isIncome() -> Bool { type == .income }
    func isExpense() -> Bool { type == .expense }

    mutating func softDelete() { isDeleted = true; updatedAt = Date() }
    mutating func updateCategory(_ newCategory: BudgetCategory) { category = newCategory; updatedAt = Date() }
}

// MARK: - Transaction Type

enum TransactionType: String, Codable, CaseIterable {
    case income = "INCOME"
    case expense = "EXPENSE"

    var displayName: String {
        switch self {
        case .income: return "Income"
        case .expense: return "Expense"
        }
    }

    var iconName: String {
        switch self {
        case .income: return "arrow.down.circle.fill"
        case .expense: return "arrow.up.circle.fill"
        }
    }
}

// MARK: - Transaction Source

enum TransactionSource: String, Codable, CaseIterable {
    case cashManual = "CASH_MANUAL"   // sent by iOS for manual entry
    case cardAuto = "CARD_AUTO"       // iOS-only: a manual entry paid by card (sent as MANUAL + payment_method CARD)
    case manual = "MANUAL"            // returned by backend for manual
    case monobank = "MONOBANK"        // returned by backend for Monobank

    var displayName: String {
        switch self {
        case .cardAuto, .monobank: return "Card (Auto)"
        case .cashManual, .manual: return "Cash (Manual)"
        }
    }

    var iconName: String {
        switch self {
        case .cardAuto, .monobank: return "creditcard.fill"
        case .cashManual, .manual: return "banknote.fill"
        }
    }

    var isAutomatic: Bool { self == .monobank }

    /// Backend payment_method: CARD or CASH.
    var paymentMethod: String {
        switch self {
        case .cardAuto, .monobank: return "CARD"
        case .cashManual, .manual: return "CASH"
        }
    }
}
