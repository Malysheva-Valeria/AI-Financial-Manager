//
//  Budget.swift
//  Pet-IOS-Project
//
//  Domain Entity - Budget (matches backend BudgetModel)
//

import Foundation

struct Budget: Identifiable, Codable, Equatable {
    // Backend uses int IDs serialized as strings (e.g. "1")
    let id: String
    let userId: String

    var monthlyIncome: Money
    var allocatedNeeds: Money
    var allocatedWants: Money
    var allocatedSavings: Money
    let periodStartDate: Date
    let periodEndDate: Date
    let createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString,
        userId: String = "",
        monthlyIncome: Money,
        allocatedNeeds: Money,
        allocatedWants: Money,
        allocatedSavings: Money,
        periodStartDate: Date,
        periodEndDate: Date,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.userId = userId
        self.monthlyIncome = monthlyIncome
        self.allocatedNeeds = allocatedNeeds
        self.allocatedWants = allocatedWants
        self.allocatedSavings = allocatedSavings
        self.periodStartDate = periodStartDate
        self.periodEndDate = periodEndDate
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    // MARK: - Factory

    static func create503020(
        userId: String = "",
        monthlyIncome: Money,
        periodStartDate: Date,
        periodEndDate: Date
    ) -> Budget {
        return Budget(
            userId: userId,
            monthlyIncome: monthlyIncome,
            allocatedNeeds: monthlyIncome * Decimal(0.50),
            allocatedWants: monthlyIncome * Decimal(0.30),
            allocatedSavings: monthlyIncome * Decimal(0.20),
            periodStartDate: periodStartDate,
            periodEndDate: periodEndDate
        )
    }

    // MARK: - Business Logic

    func getTotalBudget() -> Money { allocatedNeeds + allocatedWants + allocatedSavings }

    func getAllocated(for category: BudgetCategory) -> Money {
        switch category {
        case .needs: return allocatedNeeds
        case .wants: return allocatedWants
        case .savings: return allocatedSavings
        }
    }

    func getSafeToSpend(spent: Money, currentDate: Date = Date()) -> Money {
        let remaining = allocatedWants - spent
        let daysLeft = Calendar.current.dateComponents([.day], from: currentDate, to: periodEndDate).day ?? 0
        guard daysLeft > 0 else { return Money.zero(currency: monthlyIncome.currency) }
        let safeDaily = remaining / Decimal(daysLeft + 1)
        return safeDaily.isPositive ? safeDaily : Money.zero(currency: monthlyIncome.currency)
    }

    func isActive(on date: Date = Date()) -> Bool { date >= periodStartDate && date <= periodEndDate }

    mutating func updateIncome(_ newIncome: Money) {
        monthlyIncome = newIncome
        allocatedNeeds = newIncome * Decimal(0.50)
        allocatedWants = newIncome * Decimal(0.30)
        allocatedSavings = newIncome * Decimal(0.20)
        updatedAt = Date()
    }
}
