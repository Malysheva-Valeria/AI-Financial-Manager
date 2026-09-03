//
//  AIAdvisorService.swift
//  Pet-IOS-Project
//
//  Concrete AIAdvisorProtocol backed by AdvisorEndpoint — converts DTOs to
//  Domain-level types so UseCases never see network shapes.
//

import Foundation

class AIAdvisorService: AIAdvisorProtocol {
    private let endpoint: AdvisorEndpointProtocol

    init() {
        self.endpoint = AdvisorEndpoint()
    }

    init(endpoint: AdvisorEndpointProtocol) {
        self.endpoint = endpoint
    }

    func getAdvice(question: String) async throws -> AIAdviceResponse {
        let response = try await endpoint.getAdvice(question: question)
        return AIAdviceResponse(advice: response.advice)
    }
}
