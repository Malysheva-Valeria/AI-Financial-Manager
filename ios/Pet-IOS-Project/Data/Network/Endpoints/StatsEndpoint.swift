//
//  StatsEndpoint.swift
//  Pet-IOS-Project
//
//  Spending statistics and budget history (maps to /api/v1/transactions/summary
//  and GET /api/v1/budgets/)
//

import Foundation

protocol StatsProviding {
    func summary(start: Date, end: Date) async throws -> SpendingSummary
    func budgetHistory() async throws -> [BudgetHistoryItem]
}

struct SpendingSummary: Equatable {
    struct DailyExpense: Equatable, Identifiable {
        var id: String { date }
        let date: String
        let amount: Double
    }

    let totalIncome: Double
    let totalExpense: Double
    let net: Double
    let needs: Double
    let wants: Double
    let savings: Double
    let daily: [DailyExpense]
}

struct BudgetHistoryItem: Equatable, Identifiable {
    var id: String { periodStart }
    let periodStart: String
    let periodEnd: String
    let monthlyIncome: Double
    let currency: String
}

class StatsEndpoint: StatsProviding {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let client = APIClient.shared

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    func summary(start: Date, end: Date) async throws -> SpendingSummary {
        let s = Self.dayFormatter.string(from: start)
        let e = Self.dayFormatter.string(from: end)
        let dto: SummaryDTO = try await client.request("/transactions/summary?start=\(s)&end=\(e)")
        return SpendingSummary(
            totalIncome: dto.totalIncome,
            totalExpense: dto.totalExpense,
            net: dto.net,
            needs: dto.expenseByCategory["NEEDS"] ?? 0,
            wants: dto.expenseByCategory["WANTS"] ?? 0,
            savings: dto.expenseByCategory["SAVINGS"] ?? 0,
            daily: dto.dailyExpenses.map { SpendingSummary.DailyExpense(date: $0.date, amount: $0.amount) }
        )
    }

    func budgetHistory() async throws -> [BudgetHistoryItem] {
        let dtos: [BudgetDTO] = try await client.request("/budgets/")
        return dtos.map {
            BudgetHistoryItem(
                periodStart: $0.periodStartDate, periodEnd: $0.periodEndDate,
                monthlyIncome: NSDecimalNumber(decimal: $0.monthlyIncome).doubleValue, currency: $0.currency
            )
        }
    }
}

private struct SummaryDTO: Codable {
    struct Daily: Codable {
        let date: String
        let amount: Double
    }

    let totalIncome: Double
    let totalExpense: Double
    let net: Double
    let expenseByCategory: [String: Double]
    let dailyExpenses: [Daily]

    enum CodingKeys: String, CodingKey {
        case net
        case totalIncome = "total_income"
        case totalExpense = "total_expense"
        case expenseByCategory = "expense_by_category"
        case dailyExpenses = "daily_expenses"
    }
}
