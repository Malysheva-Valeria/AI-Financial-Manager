// AI advisor abstraction.

import Foundation

struct AIAdviceResponse {
    let advice: String
    /// Present when the reply came from the budget coach (user has an active budget).
    var plan: PersonalPlan? = nil
    /// The coach changed something (income, a bill, a goal, a cash expense): other screens and
    /// the widget must reload.
    var changedData: Bool = false
}

struct PlanObligation: Identifiable, Equatable {
    let id: Int
    let name: String
    let amount: Decimal
}

struct PlanGoal: Identifiable, Equatable {
    let id: Int
    let name: String
    let targetAmount: Decimal
    let savedAmount: Decimal
    let deadline: String?
    let monthlyContribution: Decimal
    let feasible: Bool
    let achievableBy: String?
    let progress: Double
    /// When the goal is reached at the user's actual saving pace (from bank/transaction history).
    var realisticDate: String? = nil
    /// nil = unknown (no deadline or no history).
    var onPace: Bool? = nil
}

struct SuggestedObligation: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let amount: Decimal
}

struct CashSummary: Equatable {
    let withdrawnThisPeriod: Decimal
    let loggedThisPeriod: Decimal
    let unloggedThisPeriod: Decimal
    let onHand: Decimal
}

struct PersonalPlan: Equatable {
    enum Status: String {
        case onTrack = "ON_TRACK"
        case overspent = "OVERSPENT"
        case goalsTooAggressive = "GOALS_TOO_AGGRESSIVE"
        case obligationsExceedIncome = "OBLIGATIONS_EXCEED_INCOME"
        /// Irregular income and nothing received yet this period.
        case waitingForIncome = "WAITING_FOR_INCOME"
    }

    /// Irregular income: how often money usually comes, predicted by the server.
    struct IncomeRhythm: Equatable {
        let intervalDays: Int
        let typicalAmount: Decimal
        let nextExpected: String
        let overdue: Bool
    }

    let currency: String
    let income: Decimal
    let obligations: [PlanObligation]
    let obligationsTotal: Decimal
    let goals: [PlanGoal]
    let goalsMonthlyTotal: Decimal
    let dailyAllowance: Decimal
    let remainingPool: Decimal
    let daysLeft: Int
    let status: Status
    var avgMonthlySurplus: Decimal? = nil
    var suggestedObligations: [SuggestedObligation] = []
    var cash: CashSummary? = nil
    var incomeMode: IncomeMode = .monthly
    /// Days the daily allowance is spread over (to the next expected payment for irregular income).
    var allowanceDays: Int? = nil
    var receivedThisPeriod: Decimal? = nil
    var carriedOver: Decimal? = nil
    var incomeRhythm: IncomeRhythm? = nil
}

enum PurchaseVerdict: String {
    case ok = "OK"
    case caution = "CAUTION"
    case notRecommended = "NOT_RECOMMENDED"
}

struct PurchaseCheck {
    let verdict: PurchaseVerdict
    let amount: Money
    let remainingMonthAfter: Money
    let dailyBefore: Money
    let dailyAfter: Money
    let daysLeft: Int
    /// Server-written explanation in the advisor's tone; empty → the app's own sentence.
    var comment: String = ""
}

protocol AIAdvisorProtocol {
    func getAdvice(question: String) async throws -> AIAdviceResponse
    func validatePurchase(amount: Decimal) async throws -> PurchaseCheck

    func getPlan() async throws -> PersonalPlan
    func addObligation(name: String, amount: Decimal) async throws -> PersonalPlan
    func deleteObligation(id: Int) async throws
    func addGoal(name: String, targetAmount: Decimal, deadline: Date?) async throws -> PersonalPlan
    func contributeToGoal(id: Int, amount: Decimal) async throws -> PersonalPlan
    func deleteGoal(id: Int) async throws
}
