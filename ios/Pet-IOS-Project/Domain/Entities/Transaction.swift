// Transaction entity.

import Foundation

struct Transaction: Identifiable, Codable, Equatable {
    /// API limit for `description` (longer text is rejected with 422).
    static let maxDescriptionLength = 255

    /// The API's time zone: its "today" (and "not in the future" rule) is the Kyiv date.
    static let serverTimeZone = TimeZone(identifier: "Europe/Kyiv")!

    /// Latest allowed transaction date: today in Kyiv.
    static func latestAllowedDate(now: Date = Date(), calendar: Calendar = .current) -> Date {
        var kyiv = Calendar(identifier: .gregorian)
        kyiv.timeZone = serverTimeZone
        let day = kyiv.dateComponents([.year, .month, .day], from: now)
        var end = DateComponents(year: day.year, month: day.month, day: day.day, hour: 23, minute: 59, second: 59)
        end.calendar = calendar
        return calendar.date(from: end) ?? now
    }

    /// List title: note, else subcategory, else 50/30/20 group.
    var displayTitle: String {
        let note = description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !note.isEmpty { return note }
        return subcategoryName ?? category.displayName
    }

    /// How much this expense took from the budget. Bank imports (Monobank) store expenses with a
    /// negative sign, hand-entered ones with a positive one; both are spending, so the size counts.
    var spentAmount: Decimal {
        let value = amount.amount
        return value < 0 ? -value : value
    }

    /// A new size from the edit form with the stored sign kept: a bank-style negative expense
    /// stays negative, so the API sees the same kind of record.
    func amountKeepingSign(size: Decimal) -> Money {
        let magnitude = size < 0 ? -size : size
        return Money(amount: amount.amount < 0 ? -magnitude : magnitude, currency: amount.currency)
    }

    /// Signed amount, e.g. "−120,00 ₴" or "+5 000,00 ₴".
    var signedDisplayAmount: String {
        (type == .income ? "+" : "−") + Money(amount: spentAmount, currency: amount.currency).formatted
    }

    /// Spent ÷ budget for progress bars and "%": never negative, 0 without a budget, may exceed 1.
    static func spentShare(spent: Decimal, of budget: Decimal) -> Double {
        guard budget > 0, spent > 0 else { return 0 }
        return NSDecimalNumber(decimal: spent / budget).doubleValue
    }

    /// Localized name of the subcategory key, or the raw label for a key the app does not know.
    var subcategoryName: String? {
        let key = subcategory?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !key.isEmpty else { return nil }
        return Category.forSubcategory(key)?.localizedName ?? key
    }

    // Backend uses int IDs serialized as strings (e.g. "42")
    let id: String
    let userId: String

    var type: TransactionType
    var amount: Money
    var source: TransactionSource
    var category: BudgetCategory
    var description: String?
    /// Subcategory key ("groceries", "transport"); nil on legacy rows.
    var subcategory: String?
    var transactionDate: Date
    var monobankSyncedAt: Date?
    var monobankTransactionId: String?
    var isDeleted: Bool
    let createdAt: Date
    var updatedAt: Date
    /// The API's payment_method as stored: "CARD", "CASH" or "CASH_WITHDRAWAL" (an ATM cash-out
    /// imported from the bank); nil for rows built on the device.
    var paymentMethod: String?

    init(
        id: String = UUID().uuidString,
        userId: String = "",
        type: TransactionType,
        amount: Money,
        source: TransactionSource,
        category: BudgetCategory,
        description: String? = nil,
        subcategory: String? = nil,
        transactionDate: Date = Date(),
        monobankSyncedAt: Date? = nil,
        monobankTransactionId: String? = nil,
        isDeleted: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        paymentMethod: String? = nil
    ) {
        self.id = id
        self.userId = userId
        self.type = type
        self.amount = amount
        self.source = source
        self.category = category
        self.description = description
        self.subcategory = subcategory
        self.transactionDate = transactionDate
        self.monobankSyncedAt = monobankSyncedAt
        self.monobankTransactionId = monobankTransactionId
        self.isDeleted = isDeleted
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.paymentMethod = paymentMethod
    }

    static let cashWithdrawalMethod = "CASH_WITHDRAWAL"

    /// Imported from the bank statement (the API keeps its amount, date and payment method).
    var isBankImport: Bool { source == .monobank || monobankTransactionId != nil }

    /// An ATM cash-out: money moved into the cash wallet, not spending by itself (the API's plan
    /// counts the cash spent from it separately).
    var isCashWithdrawal: Bool { paymentMethod == Self.cashWithdrawalMethod }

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

extension Array where Element == Transaction {
    /// Spent in a 50/30/20 group; ATM withdrawals are excluded.
    func spent(in category: BudgetCategory) -> Decimal {
        filter { $0.type == .expense && $0.category == category && !$0.isCashWithdrawal }
            .reduce(Decimal.zero) { $0 + $1.spentAmount }
    }
}
