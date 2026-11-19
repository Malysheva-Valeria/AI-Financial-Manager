// AIAdvisorProtocol backed by AdvisorEndpoint.

import Foundation

class AIAdvisorService: AIAdvisorProtocol {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let endpoint: AdvisorEndpointProtocol

    init() {
        self.endpoint = AdvisorEndpoint()
    }

    init(endpoint: AdvisorEndpointProtocol) {
        self.endpoint = endpoint
    }

    /// Uses the budget coach (/plan/chat) when the user has an active budget; without one
    /// the coach has no income to plan with (404), so fall back to general advice.
    func getAdvice(question: String) async throws -> AIAdviceResponse {
        do {
            let response = try await endpoint.planChat(message: question)
            return AIAdviceResponse(advice: response.reply, plan: response.plan.toDomain(),
                                    changedData: !(response.applied ?? []).isEmpty)
        } catch NetworkError.httpError(404, _) {
            let response = try await endpoint.getAdvice(question: question)
            return AIAdviceResponse(advice: response.advice)
        }
    }

    func getPlan() async throws -> PersonalPlan {
        try await endpoint.getPlan().toDomain()
    }

    func addObligation(name: String, amount: Decimal) async throws -> PersonalPlan {
        try await endpoint.addObligation(name: name, amount: amount).toDomain()
    }

    func deleteObligation(id: Int) async throws {
        try await endpoint.deleteObligation(id: id)
    }

    func addGoal(name: String, targetAmount: Decimal, deadline: Date?) async throws -> PersonalPlan {
        var deadlineString: String?
        if let deadline {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            f.locale = Locale(identifier: "en_US_POSIX")
            deadlineString = f.string(from: deadline)
        }
        return try await endpoint.addGoal(name: name, targetAmount: targetAmount, deadline: deadlineString).toDomain()
    }

    func contributeToGoal(id: Int, amount: Decimal) async throws -> PersonalPlan {
        try await endpoint.contributeToGoal(id: id, amount: amount).toDomain()
    }

    func deleteGoal(id: Int) async throws {
        try await endpoint.deleteGoal(id: id)
    }

    func validatePurchase(amount: Decimal) async throws -> PurchaseCheck {
        let r = try await endpoint.validatePurchase(amount: amount, language: DeviceTokenEndpoint.appLanguage)
        return PurchaseCheck(
            verdict: PurchaseVerdict(rawValue: r.verdict) ?? .caution,
            amount: Money(amount: r.amount, currency: r.currency),
            remainingMonthAfter: Money(amount: r.remainingMonthAfter, currency: r.currency),
            dailyBefore: Money(amount: r.safeToSpendDailyBefore, currency: r.currency),
            dailyAfter: Money(amount: r.safeToSpendDailyAfter, currency: r.currency),
            daysLeft: r.daysLeft,
            comment: r.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}
