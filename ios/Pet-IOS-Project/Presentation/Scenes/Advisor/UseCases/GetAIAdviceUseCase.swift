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

class GetAIAdviceUseCase {
    func execute(query: String) async throws -> AIAdviceResponse {
        // Simulation of API call
        // In the future, this will call the backend AI endpoint
        try await Task.sleep(nanoseconds: 1 * 1_000_000_000)
        
        return AIAdviceResponse(advice: "That's an interesting question about '\(query)'. Generally, I recommend following the 50/30/20 rule: 50% for needs, 30% for wants, and 20% for savings.")
    }
}
