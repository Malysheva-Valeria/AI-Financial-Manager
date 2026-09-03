//
//  Transaction.swift
//  Pet-IOS-Project
//
//  Domain Entity - Transaction (matches backend TransactionModel)
//

import Foundation

struct Transaction: Identifiable, Codable, Equatable {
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

    func isAutomatic() -> Bool { source == .cardAuto || source == .monobank }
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
    case cardAuto = "CARD_AUTO"       // sent by iOS for auto (legacy)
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

    var isAutomatic: Bool { self == .cardAuto || self == .monobank }
}
