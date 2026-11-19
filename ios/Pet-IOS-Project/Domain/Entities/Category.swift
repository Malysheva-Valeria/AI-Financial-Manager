// Expense category.

import Foundation

/// Expense category for transactions
struct Category: Identifiable, Codable, Equatable {
    /// Unique identifier
    let id: UUID
    
    /// Category name
    let name: String
    
    /// Budget category (NEEDS, WANTS, SAVINGS)
    let budgetCategory: BudgetCategory
    
    /// Icon name (SF Symbols)
    let iconName: String
    
    /// Is system category (cannot be deleted)
    let isSystem: Bool

    /// Stable English key sent to the API as the transaction's `subcategory` ("groceries").
    let key: String
    
    /// Computed icon property for backward compatibility
    var icon: String {
        iconName
    }
    
    /// Name in the app language.
    var localizedName: String {
        name.localized
    }
    
    init(
        id: UUID = UUID(),
        name: String,
        budgetCategory: BudgetCategory,
        iconName: String = "tag.fill",
        isSystem: Bool = false,
        key: String? = nil
    ) {
        self.id = id
        self.name = name
        self.budgetCategory = budgetCategory
        self.iconName = iconName
        self.isSystem = isSystem
        self.key = key ?? name.lowercased()
    }
}

// MARK: - Predefined Categories

extension Category {
    static let housing = Category(
        name: "Housing",
        budgetCategory: .needs,
        iconName: "house.fill",
        isSystem: true,
        key: "housing"
    )
    
    static let groceries = Category(
        name: "Groceries",
        budgetCategory: .needs,
        iconName: "cart.fill",
        isSystem: true,
        key: "groceries"
    )
    
    static let food = Category(
        name: "Food",
        budgetCategory: .needs,
        iconName: "fork.knife.circle.fill",
        isSystem: true,
        key: "food"
    )
    
    static let transport = Category(
        name: "Transport",
        budgetCategory: .needs,
        iconName: "car.fill",
        isSystem: true,
        key: "transport"
    )
    
    static let utilities = Category(
        name: "Utilities",
        budgetCategory: .needs,
        iconName: "bolt.fill",
        isSystem: true,
        key: "utilities"
    )
    
    static let entertainment = Category(
        name: "Entertainment",
        budgetCategory: .wants,
        iconName: "tv.fill",
        isSystem: true,
        key: "entertainment"
    )
    
    static let dining = Category(
        name: "Dining Out",
        budgetCategory: .wants,
        iconName: "fork.knife",
        isSystem: true,
        key: "dining"
    )
    
    static let savings = Category(
        name: "Savings",
        budgetCategory: .savings,
        iconName: "banknote.fill",
        isSystem: true,
        key: "savings"
    )
    
    /// The category behind a stored subcategory key; nil for unknown or missing keys.
    static func forSubcategory(_ key: String?) -> Category? {
        guard let key = key?.trimmingCharacters(in: .whitespaces).lowercased(), !key.isEmpty else { return nil }
        return systemCategories.first { $0.key == key }
    }

    static let systemCategories: [Category] = [
        .groceries, .housing, .food, .transport, .utilities,
        .entertainment, .dining, .savings
    ]
}
