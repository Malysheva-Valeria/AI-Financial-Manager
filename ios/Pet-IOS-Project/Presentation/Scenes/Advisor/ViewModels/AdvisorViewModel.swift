//
//  AdvisorViewModel.swift
//  Pet-IOS-Project
//
//  ViewModel for AI Advisor Screen
//

import Foundation
import Combine

struct ChatMessage: Identifiable {
    let id = UUID()
    let content: String
    let isUser: Bool
    let timestamp: Date
}

@MainActor
class AdvisorViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    // MARK: - Published Properties
    
    @Published var messages: [ChatMessage] = []
    @Published var inputText: String = ""
    @Published var isLoading: Bool = false
    /// Latest plan returned by the budget coach (nil until the user has a budget and chats).
    @Published var plan: PersonalPlan?
    
    // MARK: - Use Case

    private let getAIAdviceUseCase: GetAIAdviceUseCaseProtocol

    convenience init() {
        self.init(useCase: GetAIAdviceUseCase())
    }

    init(useCase: GetAIAdviceUseCaseProtocol) {
        self.getAIAdviceUseCase = useCase
        // Welcome message
        messages.append(ChatMessage(
            content: "Hi! I'm your AI financial advisor. Ask me about purchases or spending decisions!".localized,
            isUser: false,
            timestamp: Date()
        ))
    }
    
    // MARK: - Actions

    /// Re-reads the plan (e.g. after the plan sheet closes) so the allowance strip stays current.
    func refreshPlan() async {
        if let fresh = try? await AIAdvisorService().getPlan() { plan = fresh }
    }
    
    func sendMessage() async {
        guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        let userMessage = inputText
        inputText = ""
        
        // Add user message
        messages.append(ChatMessage(
            content: userMessage,
            isUser: true,
            timestamp: Date()
        ))
        
        isLoading = true
        
        do {
            let response = try await getAIAdviceUseCase.execute(query: userMessage)
            
            if let plan = response.plan { self.plan = plan }

            // Add AI response
            messages.append(ChatMessage(
                content: response.advice,
                isUser: false,
                timestamp: Date()
            ))
        } catch {
            // Say *why* when we know (offline, timeout, rate limit, validation); generic otherwise.
            let reason = (error as? NetworkError)?.errorDescription
            messages.append(ChatMessage(
                content: reason ?? "Sorry, I couldn't process your request. Please try again.".localized,
                isUser: false,
                timestamp: Date()
            ))
        }
        
        isLoading = false
    }
}

// MARK: - Purchase check ("Can I afford it?")

@MainActor
class PurchaseCheckViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var amountText: String = ""
    @Published var result: PurchaseCheck?
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let useCase: ValidatePurchaseUseCaseProtocol

    convenience init() {
        self.init(useCase: ValidatePurchaseUseCase())
    }

    init(useCase: ValidatePurchaseUseCaseProtocol) {
        self.useCase = useCase
    }

    /// Accepts both "1500.50" and "1500,50" (Ukrainian keyboards use a comma).
    var parsedAmount: Decimal? {
        Money.parseUserAmount(amountText)
    }

    func check() async {
        guard let amount = parsedAmount else { return }
        isLoading = true
        errorMessage = nil
        result = nil
        defer { isLoading = false }
        do {
            result = try await useCase.execute(amount: amount)
        } catch NetworkError.httpError(404, _) {
            errorMessage = "Create a budget first to check purchases.".localized
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Personal plan screen

@MainActor
class PlanViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var plan: PersonalPlan?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var hasBudget = true

    private let service: AIAdvisorProtocol

    convenience init() {
        self.init(service: AIAdvisorService())
    }

    init(service: AIAdvisorProtocol) {
        self.service = service
    }

    static func parseAmount(_ text: String) -> Decimal? {
        Money.parseUserAmount(text)
    }

    func load() async {
        await perform { self.plan = try await self.service.getPlan() }
    }

    func addObligation(name: String, amountText: String) async {
        guard let amount = Self.parseAmount(amountText),
              !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        await perform { self.plan = try await self.service.addObligation(name: name, amount: amount) }
    }

    func deleteObligation(_ obligation: PlanObligation) async {
        await perform {
            try await self.service.deleteObligation(id: obligation.id)
            self.plan = try await self.service.getPlan()
        }
    }

    func addGoal(name: String, targetText: String, deadline: Date?) async {
        guard let target = Self.parseAmount(targetText),
              !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        await perform { self.plan = try await self.service.addGoal(name: name, targetAmount: target, deadline: deadline) }
    }

    func contribute(to goal: PlanGoal, amountText: String) async {
        guard let amount = Self.parseAmount(amountText) else { return }
        await perform { self.plan = try await self.service.contributeToGoal(id: goal.id, amount: amount) }
    }

    func deleteGoal(_ goal: PlanGoal) async {
        await perform {
            try await self.service.deleteGoal(id: goal.id)
            self.plan = try await self.service.getPlan()
        }
    }

    /// Runs one plan request at a time: a second tap while one is in flight is ignored
    /// (double taps used to add the same obligation/goal/contribution twice).
    private func perform(_ work: () async throws -> Void) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await work()
            hasBudget = true
        } catch NetworkError.httpError(404, _) {
            hasBudget = false
        } catch {
            errorMessage = error.userMessage(fallback: "Something went wrong. Please try again.".localized)
        }
    }
}
