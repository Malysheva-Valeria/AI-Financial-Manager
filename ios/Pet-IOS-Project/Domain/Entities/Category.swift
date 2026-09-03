//
//  Category.swift
//  Pet-IOS-Project
//
//  Domain Entity - Expense Category
//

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
    
    /// Computed icon property for backward compatibility
    var icon: String {
        iconName
    }
    
    /// Ukrainian name
    var ukrainianName: String {
        switch name {
        case "Housing": return "Житло"
        case "Food": return "Їжа"
        case "Utilities": return "Комунальні"
        case "Entertainment": return "Розваги"
        case "Dining Out": return "Ресторани"
        case "Savings": return "Заощадження"
        case "Groceries": return "Продукти"
        case "Transport": return "Транспорт"
        default: return name
        }
    }
    
    init(
        id: UUID = UUID(),
        name: String,
        budgetCategory: BudgetCategory,
        iconName: String = "tag.fill",
        isSystem: Bool = false
    ) {
        self.id = id
        self.name = name
        self.budgetCategory = budgetCategory
        self.iconName = iconName
        self.isSystem = isSystem
    }
}

// MARK: - Predefined Categories

extension Category {
    static let housing = Category(
        name: "Housing",
        budgetCategory: .needs,
        iconName: "house.fill",
        isSystem: true
    )
    
    static let groceries = Category(
        name: "Groceries",
        budgetCategory: .needs,
        iconName: "cart.fill",
        isSystem: true
    )
    
    static let food = Category(
        name: "Food",
        budgetCategory: .needs,
        iconName: "fork.knife.circle.fill",
        isSystem: true
    )
    
    static let transport = Category(
        name: "Transport",
        budgetCategory: .needs,
        iconName: "car.fill",
        isSystem: true
    )
    
    static let utilities = Category(
        name: "Utilities",
        budgetCategory: .needs,
        iconName: "bolt.fill",
        isSystem: true
    )
    
    static let entertainment = Category(
        name: "Entertainment",
        budgetCategory: .wants,
        iconName: "tv.fill",
        isSystem: true
    )
    
    static let dining = Category(
        name: "Dining Out",
        budgetCategory: .wants,
        iconName: "fork.knife",
        isSystem: true
    )
    
    static let savings = Category(
        name: "Savings",
        budgetCategory: .savings,
        iconName: "banknote.fill",
        isSystem: true
    )
    
    static let systemCategories: [Category] = [
        .groceries, .housing, .food, .transport, .utilities,
        .entertainment, .dining, .savings
    ]
}
