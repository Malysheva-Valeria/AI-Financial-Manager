//
//  AIAdvisorProtocol.swift
//  Pet-IOS-Project
//
//  Domain-facing abstraction over the AI advisor backend — UseCases depend
//  on this, not on AdvisorEndpoint/its DTOs directly.
//

import Foundation

struct AIAdviceResponse {
    let advice: String
}

protocol AIAdvisorProtocol {
    func getAdvice(question: String) async throws -> AIAdviceResponse
}
