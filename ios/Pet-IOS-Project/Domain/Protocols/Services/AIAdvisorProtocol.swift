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

enum PurchaseVerdict: String {
    case ok = "OK"
    case caution = "CAUTION"
    case notRecommended = "NOT_RECOMMENDED"
}

struct PurchaseCheck {
    let verdict: PurchaseVerdict
    let amount: Money
    let remainingWantsAfter: Money
    let dailyBefore: Money
    let dailyAfter: Money
    let daysLeft: Int
}

protocol AIAdvisorProtocol {
    func getAdvice(question: String) async throws -> AIAdviceResponse
    func validatePurchase(amount: Decimal) async throws -> PurchaseCheck
}
