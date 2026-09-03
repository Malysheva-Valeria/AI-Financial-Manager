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
            fatalError("Cannot add different currencies: \(lhs.currency) and \(rhs.currency)")
        }
        return Money(amount: lhs.amount + rhs.amount, currency: lhs.currency)
    }
    
    /// Subtract money (same currency only)
    static func - (lhs: Money, rhs: Money) -> Money {
        guard lhs.currency == rhs.currency else {
            fatalError("Cannot subtract different currencies")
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
            fatalError("Cannot compare different currencies")
        }
        return lhs.amount < rhs.amount
    }
}

// MARK: - Convenience Initializers

extension Money {
    /// Create zero money
    static func zero(currency: String = "UAH") -> Money {
        return Money(amount: 0, currency: currency)
    }
    
    /// Create from double (use only when needed, prefer Decimal)
    static func fromDouble(_ amount: Double, currency: String = "UAH") -> Money {
        return Money(amount: Decimal(amount), currency: currency)
    }
}
