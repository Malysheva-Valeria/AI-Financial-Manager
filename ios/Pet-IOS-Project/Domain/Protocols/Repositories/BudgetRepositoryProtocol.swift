//
//  BudgetRepositoryProtocol.swift
//  Pet-IOS-Project
//

import Foundation

struct SafeToSpendDetails {
    let dailyAmount: Money
    let daysLeft: Int
    let remainingBudget: Money
}

protocol BudgetRepositoryProtocol {
    func getCurrentBudget() async throws -> Budget
    func createBudget(monthlyIncome: Money, periodStartDate: Date, periodEndDate: Date) async throws -> Budget
    func getSafeToSpend() async throws -> SafeToSpendDetails
}
