// Advisor API (/api/v1/advisor).

import Foundation

protocol AdvisorEndpointProtocol {
    func getAdvice(question: String) async throws -> GeneralAdviceResponse
    func validatePurchase(amount: Decimal, language: String) async throws -> ValidatePurchaseResponse
    func planChat(message: String) async throws -> PlanChatResponseDTO
    func getPlan() async throws -> PlanDTO
    func addObligation(name: String, amount: Decimal) async throws -> PlanDTO
    func deleteObligation(id: Int) async throws
    func addGoal(name: String, targetAmount: Decimal, deadline: String?) async throws -> PlanDTO
    func contributeToGoal(id: Int, amount: Decimal) async throws -> PlanDTO
    func deleteGoal(id: Int) async throws
}

class AdvisorEndpoint: AdvisorEndpointProtocol {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let client = APIClient.shared

    // MARK: Personal plan (maps to /api/v1/plan/*)

    /// GET /api/v1/plan/chat/history — saved conversation, oldest first; older pages via beforeId.
    func chatHistory(limit: Int, beforeId: Int?) async throws -> ChatHistoryDTO {
        var path = "/plan/chat/history?limit=\(limit)"
        if let beforeId { path += "&before_id=\(beforeId)" }
        return try await client.request(path, method: .get)
    }

    /// DELETE /api/v1/plan/chat/history
    func clearChatHistory() async throws {
        struct EmptyResponse: Codable {}
        let _: EmptyResponse = try await client.request("/plan/chat/history", method: .delete)
    }

    /// POST /api/v1/plan/chat — budget coach: records obligations/goals, recomputes plan, replies
    func planChat(message: String) async throws -> PlanChatResponseDTO {
        struct Request: Codable { let message: String }
        return try await client.request("/plan/chat", method: .post, body: Request(message: message))
    }

    func getPlan() async throws -> PlanDTO {
        try await client.request("/plan/")
    }

    func addObligation(name: String, amount: Decimal) async throws -> PlanDTO {
        struct Request: Codable { let name: String; let amount: Decimal }
        return try await client.request("/plan/obligations", method: .post, body: Request(name: name, amount: amount))
    }

    func deleteObligation(id: Int) async throws {
        struct EmptyResponse: Codable {}
        let _: EmptyResponse = try await client.request("/plan/obligations/\(id)", method: .delete)
    }

    func addGoal(name: String, targetAmount: Decimal, deadline: String?) async throws -> PlanDTO {
        struct Request: Codable {
            let name: String
            let targetAmount: Decimal
            let deadline: String?
            enum CodingKeys: String, CodingKey {
                case name, deadline
                case targetAmount = "target_amount"
            }
        }
        return try await client.request(
            "/plan/goals", method: .post,
            body: Request(name: name, targetAmount: targetAmount, deadline: deadline)
        )
    }

    func contributeToGoal(id: Int, amount: Decimal) async throws -> PlanDTO {
        struct Request: Codable { let amount: Decimal }
        return try await client.request("/plan/goals/\(id)/contribute", method: .post, body: Request(amount: amount))
    }

    func deleteGoal(id: Int) async throws {
        struct EmptyResponse: Codable {}
        let _: EmptyResponse = try await client.request("/plan/goals/\(id)", method: .delete)
    }

    /// POST /api/v1/advisor/validate-purchase; `language` sets the comment language.
    func validatePurchase(amount: Decimal, language: String) async throws -> ValidatePurchaseResponse {
        struct Request: Codable {
            let amount: Decimal
            let language: String
        }
        return try await client.request(
            "/advisor/validate-purchase",
            method: .post,
            body: Request(amount: amount, language: language)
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
// remaining_month_before/after; remaining_wants_* are deprecated aliases, read only as a fallback.
struct ValidatePurchaseResponse: Decodable {
    let verdict: String
    let amount: Decimal
    let currency: String
    let remainingMonthBefore: Decimal
    let remainingMonthAfter: Decimal
    let safeToSpendDailyBefore: Decimal
    let safeToSpendDailyAfter: Decimal
    let daysLeft: Int
    /// The verdict as one sentence in the user's advisor tone ("" from an older API).
    let comment: String

    enum CodingKeys: String, CodingKey {
        case verdict, amount, currency, comment
        case remainingMonthBefore = "remaining_month_before"
        case remainingMonthAfter = "remaining_month_after"
        case remainingWantsBefore = "remaining_wants_before"   // deprecated alias
        case remainingWantsAfter = "remaining_wants_after"     // deprecated alias
        case safeToSpendDailyBefore = "safe_to_spend_daily_before"
        case safeToSpendDailyAfter = "safe_to_spend_daily_after"
        case daysLeft = "days_left"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        verdict = try c.decode(String.self, forKey: .verdict)
        amount = try c.decode(Decimal.self, forKey: .amount)
        currency = try c.decode(String.self, forKey: .currency)
        remainingMonthBefore = try c.decodeIfPresent(Decimal.self, forKey: .remainingMonthBefore)
            ?? c.decode(Decimal.self, forKey: .remainingWantsBefore)
        remainingMonthAfter = try c.decodeIfPresent(Decimal.self, forKey: .remainingMonthAfter)
            ?? c.decode(Decimal.self, forKey: .remainingWantsAfter)
        safeToSpendDailyBefore = try c.decode(Decimal.self, forKey: .safeToSpendDailyBefore)
        safeToSpendDailyAfter = try c.decode(Decimal.self, forKey: .safeToSpendDailyAfter)
        daysLeft = try c.decode(Int.self, forKey: .daysLeft)
        comment = try c.decodeIfPresent(String.self, forKey: .comment) ?? ""
    }
}

// MARK: - Plan DTOs — match /api/v1/plan/*

struct ChatHistoryDTO: Codable {
    struct Message: Codable {
        let id: Int
        let role: String
        let text: String
        let createdAt: String

        enum CodingKeys: String, CodingKey {
            case id, role, text
            case createdAt = "created_at"
        }
    }
    let messages: [Message]
    let hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case messages
        case hasMore = "has_more"
    }
}

/// The saved advisor conversation.
protocol AdvisorHistoryServiceProtocol {
    func chatHistory(limit: Int, beforeId: Int?) async throws -> ChatHistoryDTO
    func clearChatHistory() async throws
}

extension AdvisorEndpoint: AdvisorHistoryServiceProtocol {}

struct PlanChatResponseDTO: Codable {
    struct AppliedAction: Codable {
        /// "set_income", "add_obligation", "log_cash_expense", ...
        let type: String
    }
    let reply: String
    let plan: PlanDTO
    /// What the coach changed on the server; optional for an older API.
    let applied: [AppliedAction]?
}

struct PlanDTO: Codable {
    struct Obligation: Codable {
        let id: Int
        let name: String
        let amount: Decimal
    }

    struct Goal: Codable {
        let id: Int
        let name: String
        let targetAmount: Decimal
        let savedAmount: Decimal
        let deadline: String?
        let monthlyContribution: Decimal
        let feasible: Bool
        let achievableBy: String?
        let progress: Double
        let forecast: Forecast?

        struct Forecast: Codable {
            let realisticDate: String?
            let onPace: Bool?

            enum CodingKeys: String, CodingKey {
                case realisticDate = "realistic_date"
                case onPace = "on_pace"
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, name, deadline, feasible, progress, forecast
            case targetAmount = "target_amount"
            case savedAmount = "saved_amount"
            case monthlyContribution = "monthly_contribution"
            case achievableBy = "achievable_by"
        }
    }

    let currency: String
    let income: Decimal
    let obligations: [Obligation]
    let obligationsTotal: Decimal
    let goals: [Goal]
    let goalsMonthlyTotal: Decimal
    let dailyAllowance: Decimal
    let remainingPool: Decimal
    let daysLeft: Int
    let status: String
    let history: History?
    let suggestedObligations: [Suggested]?
    let cash: Cash?
    let incomeMode: String?
    let allowanceDays: Int?
    let receivedThisPeriod: Decimal?
    let carriedOver: Decimal?
    let incomeRhythm: Rhythm?

    struct Rhythm: Codable {
        let intervalDays: Int
        let typicalAmount: Decimal
        let nextExpected: String
        let overdue: Bool

        enum CodingKeys: String, CodingKey {
            case overdue
            case intervalDays = "interval_days"
            case typicalAmount = "typical_amount"
            case nextExpected = "next_expected"
        }
    }

    struct Cash: Codable {
        let withdrawnThisPeriod: Decimal
        let loggedThisPeriod: Decimal
        let unloggedThisPeriod: Decimal
        let onHand: Decimal

        enum CodingKeys: String, CodingKey {
            case withdrawnThisPeriod = "withdrawn_this_period"
            case loggedThisPeriod = "logged_this_period"
            case unloggedThisPeriod = "unlogged_this_period"
            case onHand = "on_hand"
        }
    }

    struct History: Codable {
        let avgMonthlySurplus: Decimal

        enum CodingKeys: String, CodingKey {
            case avgMonthlySurplus = "avg_monthly_surplus"
        }
    }

    struct Suggested: Codable {
        let name: String
        let amount: Decimal
    }

    enum CodingKeys: String, CodingKey {
        case currency, income, obligations, goals, status, history, cash
        case suggestedObligations = "suggested_obligations"
        case obligationsTotal = "obligations_total"
        case goalsMonthlyTotal = "goals_monthly_total"
        case dailyAllowance = "daily_allowance"
        case remainingPool = "remaining_pool"
        case daysLeft = "days_left"
        case incomeMode = "income_mode"
        case allowanceDays = "allowance_days"
        case receivedThisPeriod = "received_this_period"
        case carriedOver = "carried_over"
        case incomeRhythm = "income_rhythm"
    }

    func toDomain() -> PersonalPlan {
        PersonalPlan(
            currency: currency,
            income: income,
            obligations: obligations.map { PlanObligation(id: $0.id, name: $0.name, amount: $0.amount) },
            obligationsTotal: obligationsTotal,
            goals: goals.map {
                PlanGoal(id: $0.id, name: $0.name, targetAmount: $0.targetAmount, savedAmount: $0.savedAmount,
                         deadline: $0.deadline, monthlyContribution: $0.monthlyContribution,
                         feasible: $0.feasible, achievableBy: $0.achievableBy, progress: $0.progress,
                         realisticDate: $0.forecast?.realisticDate, onPace: $0.forecast?.onPace)
            },
            goalsMonthlyTotal: goalsMonthlyTotal,
            dailyAllowance: dailyAllowance,
            remainingPool: remainingPool,
            daysLeft: daysLeft,
            status: PersonalPlan.Status(rawValue: status) ?? .onTrack,
            avgMonthlySurplus: history?.avgMonthlySurplus,
            suggestedObligations: (suggestedObligations ?? []).map { SuggestedObligation(name: $0.name, amount: $0.amount) },
            cash: cash.map {
                CashSummary(withdrawnThisPeriod: $0.withdrawnThisPeriod, loggedThisPeriod: $0.loggedThisPeriod,
                            unloggedThisPeriod: $0.unloggedThisPeriod, onHand: $0.onHand)
            },
            incomeMode: IncomeMode(rawValue: incomeMode ?? "") ?? .monthly,
            allowanceDays: allowanceDays,
            receivedThisPeriod: receivedThisPeriod,
            carriedOver: carriedOver,
            incomeRhythm: incomeRhythm.map {
                PersonalPlan.IncomeRhythm(intervalDays: $0.intervalDays, typicalAmount: $0.typicalAmount,
                                          nextExpected: $0.nextExpected, overdue: $0.overdue)
            }
        )
    }
}
