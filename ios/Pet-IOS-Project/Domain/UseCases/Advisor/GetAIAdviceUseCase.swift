//
//  GetAIAdviceUseCase.swift
//  Pet-IOS-Project
//
//  Use Case for getting general AI advice
//

import Foundation

struct AIAdviceResponse {
    let advice: String
}

protocol GetAIAdviceUseCaseProtocol {
    func execute(query: String) async throws -> AIAdviceResponse
}

class GetAIAdviceUseCase: GetAIAdviceUseCaseProtocol {
    private let endpoint: AdvisorEndpointProtocol

    init(endpoint: AdvisorEndpointProtocol = AdvisorEndpoint()) {
        self.endpoint = endpoint
    }

    func execute(query: String) async throws -> AIAdviceResponse {
        let response = try await endpoint.getAdvice(question: query)
        return AIAdviceResponse(advice: response.advice)
    }
}
