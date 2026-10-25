//
//  BudgetCategory.swift
//  Pet-IOS-Project
//
//  Domain Value Object - Budget Category (50/30/20 Rule)
//

import Foundation

/// Budget categories based on 50/30/20 budgeting rule
enum BudgetCategory: String, Codable, CaseIterable {
    /// Essential expenses (50%): Housing, food, utilities, healthcare
    case needs = "NEEDS"
    
    /// Non-essential expenses (30%): Entertainment, dining out, hobbies
    case wants = "WANTS"
    
    /// Future savings (20%): Emergency fund, investments, debt repayment
    case savings = "SAVINGS"
    
    // MARK: - Business Logic
    
    /// Check if category is essential spending
    var isEssential: Bool {
        return self == .needs
    }
    
    /// Get budget percentage for category (50/30/20 rule)
    var budgetPercentage: Double {
        switch self {
        case .needs: return 0.50    // 50%
        case .wants: return 0.30    // 30%
        case .savings: return 0.20  // 20%
        }
    }
    
    /// Human-readable display name
    var displayName: String {
        switch self {
        case .needs: return "Needs".localized
        case .wants: return "Wants".localized
        case .savings: return "Savings".localized
        }
    }
    
    /// Icon name for UI
    var iconName: String {
        switch self {
        case .needs: return "house.fill"
        case .wants: return "cart.fill"
        case .savings: return "banknote.fill"
        }
    }
    
    /// Color for UI representation
    var colorName: String {
        switch self {
        case .needs: return "NeedsColor"     // Red/Orange
        case .wants: return "WantsColor"     // Blue
        case .savings: return "SavingsColor" // Green
        }
    }
}
