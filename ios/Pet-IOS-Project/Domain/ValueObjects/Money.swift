//
//  Money.swift
//  Pet-IOS-Project
//
//  Domain Value Object - Money (Amount + Currency)
//

import Foundation

/// Immutable value object representing monetary amount with currency
struct Money: Codable, Equatable, Hashable {
    /// Monetary amount (use Decimal for precision)
    let amount: Decimal
    
    /// Currency code (ISO 4217: UAH, USD, EUR)
    let currency: String
    
    // MARK: - Initialization
    
    init(amount: Decimal, currency: String = "UAH") {
        self.amount = amount
        self.currency = currency.uppercased()
    }
    
    // MARK: - Business Logic
    
    /// Check if amount is positive
    var isPositive: Bool {
        return amount > 0
    }
    
    /// Check if amount is negative (expense)
    var isNegative: Bool {
        return amount < 0
    }
    
    /// Get absolute value
    var absoluteValue: Money {
        return Money(amount: abs(amount), currency: currency)
    }
    
    /// Format as display string (e.g., "₴1,234.56")
    var formatted: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        formatter.locale = Locale(identifier: currencyLocale)
        
        return formatter.string(from: amount as NSDecimalNumber) ?? "\(amount) \(currency)"
    }
    
    /// Get locale for currency
    private var currencyLocale: String {
        switch currency {
        case "UAH": return "uk_UA"
        case "USD": return "en_US"
        case "EUR": return "en_EU"
        default: return "en_US"
        }
    }
    
    // MARK: - Arithmetic Operations
    
    /// Add money (same currency only)
    static func + (lhs: Money, rhs: Money) -> Money {
        guard lhs.currency == rhs.currency else {
            // Server data decides the currency: never crash the app over it (was fatalError).
            assertionFailure("Cannot add different currencies: \(lhs.currency) and \(rhs.currency)")
            return lhs
        }
        return Money(amount: lhs.amount + rhs.amount, currency: lhs.currency)
    }
    
    /// Subtract money (same currency only)
    static func - (lhs: Money, rhs: Money) -> Money {
        guard lhs.currency == rhs.currency else {
            assertionFailure("Cannot subtract different currencies")
            return lhs
        }
        return Money(amount: lhs.amount - rhs.amount, currency: lhs.currency)
    }
    
    /// Multiply by scalar
    static func * (lhs: Money, rhs: Decimal) -> Money {
        return Money(amount: lhs.amount * rhs, currency: lhs.currency)
    }
    
    /// Divide by scalar
    static func / (lhs: Money, rhs: Decimal) -> Money {
        return Money(amount: lhs.amount / rhs, currency: lhs.currency)
    }
    
    // MARK: - Comparison
    
    static func < (lhs: Money, rhs: Money) -> Bool {
        guard lhs.currency == rhs.currency else {
            assertionFailure("Cannot compare different currencies")
            return false
        }
        return lhs.amount < rhs.amount
    }
}

// MARK: - Convenience Initializers

extension Money {
    /// Largest amount the API stores (transactions.amount is NUMERIC(10, 2)); larger values get 422.
    static let maxTransactionAmount = Decimal(string: "99999999.99")!

    /// Strict parser for amounts typed by the user: "1500", "1 500,50", "85.4".
    /// Decimal(string:) alone parses only the numeric *prefix*, so "85б40" (a comma typed on a
    /// Cyrillic layout) became 85 and "1 500" became 1 — silently saving the wrong amount.
    static func parseUserAmount(_ text: String) -> Decimal? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{00A0}", with: "")   // NBSP thousands separator
            .replacingOccurrences(of: "\u{202F}", with: "")   // narrow NBSP (uk locale)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard cleaned.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: cleaned), value > 0 else { return nil }
        return value
    }

    /// Create zero money
    static func zero(currency: String = "UAH") -> Money {
        return Money(amount: 0, currency: currency)
    }
    
    /// Create from double (use only when needed, prefer Decimal)
    static func fromDouble(_ amount: Double, currency: String = "UAH") -> Money {
        return Money(amount: Decimal(amount), currency: currency)
    }
}
