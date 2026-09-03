//
//  AdvisorEndpoint.swift
//  Pet-IOS-Project
//
//  AI Advisor API Endpoints (maps to /api/v1/advisor/*)
//

import Foundation

protocol AdvisorEndpointProtocol {
    func getAdvice(question: String) async throws -> GeneralAdviceResponse
}

class AdvisorEndpoint: AdvisorEndpointProtocol {
    private let client = APIClient.shared
    
    /// POST /api/v1/advisor/validate-purchase
    /// Ask AI if user can afford a purchase
    func validatePurchase(
        amount: Money,
        category: BudgetCategory,
        description: String
    ) async throws -> AdvisorResponse {
        let request = AdvisorRequest(
            amount: amount.amount,
            currency: amount.currency,
            category: category.rawValue,
            description: description
        )
        
        return try await client.request(
            "/advisor/validate-purchase",
            method: .post,
            body: request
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

struct AdvisorRequest: Codable {
    let amount: Decimal
    let currency: String
    let category: String
    let description: String
}

// validate-purchase response
struct AdvisorResponse: Codable {
    let canAfford: Bool
    let recommendation: String
    let remainingBudget: Decimal?
    let safeToSpendDaily: Decimal?

    enum CodingKeys: String, CodingKey {
        case canAfford = "can_afford"
        case recommendation
        case remainingBudget = "remaining_budget"
        case safeToSpendDaily = "safe_to_spend_daily"
    }
}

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
