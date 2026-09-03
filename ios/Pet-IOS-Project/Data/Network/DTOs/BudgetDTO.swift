//
//  BudgetDTO.swift
//  Pet-IOS-Project
//
//  Budget Data Transfer Objects (matches backend BudgetResponse / SafeToSpendResponse)
//

import Foundation

// MARK: - Budget DTO

struct BudgetDTO: Codable {
    let id: String
    let userId: String
    let monthlyIncome: Decimal
    let currency: String
    let allocatedNeeds: Decimal
    let allocatedWants: Decimal
    let allocatedSavings: Decimal
    let periodStartDate: String
    let periodEndDate: String
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case monthlyIncome = "monthly_income"
        case currency
        case allocatedNeeds = "allocated_needs"
        case allocatedWants = "allocated_wants"
        case allocatedSavings = "allocated_savings"
        case periodStartDate = "period_start_date"
        case periodEndDate = "period_end_date"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    func toDomain() -> Budget? {
        // Backend returns int IDs as strings — use them directly
        guard
            let startDate = parseDate(periodStartDate),
            let endDate = parseDate(periodEndDate),
            let created = parseDate(createdAt),
            let updated = parseDate(updatedAt)
        else { return nil }

        return Budget(
            id: id,
            userId: userId,
            monthlyIncome: Money(amount: monthlyIncome, currency: currency),
            allocatedNeeds: Money(amount: allocatedNeeds, currency: currency),
            allocatedWants: Money(amount: allocatedWants, currency: currency),
            allocatedSavings: Money(amount: allocatedSavings, currency: currency),
            periodStartDate: startDate,
            periodEndDate: endDate,
            createdAt: created,
            updatedAt: updated
        )
    }

    private func parseDate(_ string: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: string) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: string) { return d }
        // Budget period dates may arrive as plain date "2026-05-01"
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df.date(from: string)
    }
}

// MARK: - Create Budget Request

struct CreateBudgetRequest: Codable {
    let monthlyIncome: Decimal
    let currency: String
    let periodStartDate: String
    let periodEndDate: String

    enum CodingKeys: String, CodingKey {
        case monthlyIncome = "monthly_income"
        case currency
        case periodStartDate = "period_start_date"
        case periodEndDate = "period_end_date"
    }
}

// MARK: - Update Budget Request

struct UpdateBudgetRequest: Codable {
    let monthlyIncome: Decimal

    enum CodingKeys: String, CodingKey {
        case monthlyIncome = "monthly_income"
    }
}

// MARK: - Safe-to-Spend Response
// Backend: { "safe_to_spend_daily": 150.0, "currency": "UAH", "days_left": 12, "remaining_wants": 1800.0 }

struct SafeToSpendResponse: Codable {
    let safeToSpendDaily: Decimal
    let currency: String
    let daysLeft: Int
    let remainingWants: Decimal

    enum CodingKeys: String, CodingKey {
        case safeToSpendDaily = "safe_to_spend_daily"
        case currency
        case daysLeft = "days_left"
        case remainingWants = "remaining_wants"
    }
}
