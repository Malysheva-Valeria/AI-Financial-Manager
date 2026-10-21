//
//  AdvisorEndpoint.swift
//  Pet-IOS-Project
//
//  AI Advisor API Endpoints (maps to /api/v1/advisor/*)
//

import Foundation

protocol AdvisorEndpointProtocol {
    func getAdvice(question: String) async throws -> GeneralAdviceResponse
    func validatePurchase(amount: Decimal) async throws -> ValidatePurchaseResponse
}

class AdvisorEndpoint: AdvisorEndpointProtocol {
    private let client = APIClient.shared

    /// POST /api/v1/advisor/validate-purchase
    /// Check whether a planned purchase fits the remaining WANTS budget
    func validatePurchase(amount: Decimal) async throws -> ValidatePurchaseResponse {
        struct Request: Codable {
            let amount: Decimal
        }
        return try await client.request(
            "/advisor/validate-purchase",
            method: .post,
            body: Request(amount: amount)
        )
    }

    /// POST /api/v1/advisor/advice
    /// Get general financial advice from AI
    func getAdvice(question: String) async throws -> GeneralAdviceResponse {
        struct AdviceRequest: Codable {
            let question: String
        }
        return try await client.request(
            "/advisor/advice",
            method: .post,
            body: AdviceRequest(question: question)
        )
    }
}

// MARK: - Advisor DTOs

// general advice response — matches POST /advisor/advice
struct GeneralAdviceResponse: Codable {
    let advice: String
    let safeToSpendDaily: Decimal?
    let currency: String

    enum CodingKeys: String, CodingKey {
        case advice
        case safeToSpendDaily = "safe_to_spend_daily"
        case currency
    }
}

// purchase check response — matches POST /advisor/validate-purchase
struct ValidatePurchaseResponse: Codable {
    let verdict: String
    let amount: Decimal
    let currency: String
    let remainingWantsBefore: Decimal
    let remainingWantsAfter: Decimal
    let safeToSpendDailyBefore: Decimal
    let safeToSpendDailyAfter: Decimal
    let daysLeft: Int

    enum CodingKeys: String, CodingKey {
        case verdict, amount, currency
        case remainingWantsBefore = "remaining_wants_before"
        case remainingWantsAfter = "remaining_wants_after"
        case safeToSpendDailyBefore = "safe_to_spend_daily_before"
        case safeToSpendDailyAfter = "safe_to_spend_daily_after"
        case daysLeft = "days_left"
    }
}
