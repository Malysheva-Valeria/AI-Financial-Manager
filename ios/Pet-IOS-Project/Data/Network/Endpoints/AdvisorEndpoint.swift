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

    // Note: there is no /advisor/validate-purchase route on the backend yet
    // (only /advisor/advice) — see Improvement Plan Phase 5 item 5. Add the
    // request/response DTOs and this method back once that endpoint exists.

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
