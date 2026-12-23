// Advisor chat view model.

import Foundation
import Combine

struct ChatMessage: Identifiable {
    let id = UUID()
    let content: String
    let isUser: Bool
    let timestamp: Date
}

/// A command the budget coach understands, offered as a chip. Tapping one puts `text` into the
/// input (it is not sent) with the cursor at `cursorOffset`, where the amount goes.
struct ChatPrompt: Identifiable, Equatable {
    let id: String
    /// Chip text, with "…" where the user fills in.
    let label: String
    /// What goes into the field.
    let text: String
    /// Cursor position in `text`, in Characters.
    let cursorOffset: Int

    /// `template` holds "%@" where the cursor goes; it is removed from the inserted text.
    init(id: String, label: String, template: String) {
        self.id = id
        self.label = label
        let marker = template.range(of: "%@")
        self.text = template.replacingOccurrences(of: "%@", with: "")
        self.cursorOffset = marker.map { template.distance(from: template.startIndex, to: $0.lowerBound) } ?? text.count
    }

    /// Phrases the server's rule parser recognises (change income, add a bill/goal, log cash,
    /// ask about a purchase), in the app language.
    static var all: [ChatPrompt] {
        [
            ChatPrompt(id: "income", label: "Change monthly budget to …".localized,
                       template: "Change monthly budget to %@".localized),
            ChatPrompt(id: "bill", label: "Add a bill …".localized,
                       template: "Add a bill %@".localized),
            ChatPrompt(id: "goal", label: "Add a goal …".localized,
                       template: "Add a goal %@".localized),
            ChatPrompt(id: "cash", label: "Paid in cash …".localized,
                       template: "Paid in cash %@".localized),
            ChatPrompt(id: "received", label: "Got money …".localized,
                       template: "Got money %@".localized),
            ChatPrompt(id: "buy", label: "Can I buy … for … UAH?".localized,
                       template: "Can I buy something for %@".localized),
        ]
    }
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
    private let notifications: NotificationCenter
    private let historyService: AdvisorHistoryServiceProtocol?

    /// Older saved messages exist on the server (shown with "Load earlier").
    @Published private(set) var hasEarlierMessages = false
    private var oldestSavedId: Int?
    private var historyLoaded = false
    private static let historyPage = 50

    convenience init() {
        self.init(useCase: GetAIAdviceUseCase(), history: AdvisorEndpoint())
    }

    init(useCase: GetAIAdviceUseCaseProtocol, notifications: NotificationCenter = .default,
         history: AdvisorHistoryServiceProtocol? = nil) {
        self.getAIAdviceUseCase = useCase
        self.notifications = notifications
        self.historyService = history
        messages.append(Self.greeting())
    }

    private static func greeting() -> ChatMessage {
        ChatMessage(
            content: "Hi! I'm your AI financial advisor. Ask me about purchases or spending decisions!".localized,
            isUser: false,
            timestamp: Date()
        )
    }

    private static func toMessages(_ saved: [ChatHistoryDTO.Message]) -> [ChatMessage] {
        saved.map { ChatMessage(content: $0.text, isUser: $0.role == "user", timestamp: parseDate($0.createdAt)) }
    }

    private static func parseDate(_ raw: String) -> Date {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        // SQLite returns times without a zone: they are UTC.
        let zoned = raw.contains("Z") || raw.contains("+") ? raw : raw + "Z"
        return withFraction.date(from: zoned) ?? plain.date(from: zoned) ?? Date()
    }

    // MARK: - History

    /// Loads the saved conversation once, under the greeting.
    func loadHistory() async {
        guard !historyLoaded, let historyService else { return }
        historyLoaded = true
        guard let page = try? await historyService.chatHistory(limit: Self.historyPage, beforeId: nil) else {
            historyLoaded = false   // offline: try again next time the screen opens
            return
        }
        let sentMeanwhile = messages.dropFirst()   // typed before the history arrived
        messages = [Self.greeting()] + Self.toMessages(page.messages) + sentMeanwhile
        oldestSavedId = page.messages.first?.id
        hasEarlierMessages = page.hasMore
    }

    func loadEarlierMessages() async {
        guard let historyService, let oldest = oldestSavedId, hasEarlierMessages else { return }
        guard let page = try? await historyService.chatHistory(limit: Self.historyPage, beforeId: oldest) else { return }
        messages.insert(contentsOf: Self.toMessages(page.messages), at: 1)
        oldestSavedId = page.messages.first?.id ?? oldest
        hasEarlierMessages = page.hasMore
    }

    func clearHistory() async {
        guard let historyService else { return }
        do {
            try await historyService.clearChatHistory()
            messages = [Self.greeting()]
            oldestSavedId = nil
            hasEarlierMessages = false
        } catch {
            messages.append(ChatMessage(
                content: (error as? NetworkError)?.errorDescription ?? "Couldn't clear the conversation.".localized,
                isUser: false,
                timestamp: Date()
            ))
        }
    }
    
    // MARK: - Actions

    /// Re-reads the plan (e.g. after the plan sheet closes) so the allowance strip stays current.
    func refreshPlan() async {
        if let fresh = try? await AIAdvisorService().getPlan() { plan = fresh }
    }
    
    /// Puts a prompt into the input without sending it; returns where the cursor goes.
    @discardableResult
    func usePrompt(_ prompt: ChatPrompt) -> String.Index {
        inputText = prompt.text
        return inputText.index(inputText.startIndex, offsetBy: min(prompt.cursorOffset, inputText.count))
    }

    /// Only the greeting so far: the chips are shown under it.
    var isEmptyChat: Bool { !messages.contains { $0.isUser } }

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
            // Plan changes from chat reload the other screens.
            if response.changedData {
                notifications.post(name: .budgetDidChange, object: nil)
            }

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
    /// Injected for tests (see TransactionListViewModel.notifications).
    private let notifications: NotificationCenter

    convenience init() {
        self.init(service: AIAdvisorService())
    }

    init(service: AIAdvisorProtocol, notifications: NotificationCenter = .default) {
        self.service = service
        self.notifications = notifications
    }

    static func parseAmount(_ text: String) -> Decimal? {
        Money.parseUserAmount(text)
    }

    func load() async {
        await perform(changesPlan: false) { self.plan = try await self.service.getPlan() }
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

    /// Runs one plan request at a time; successful changes notify the Dashboard.
    private func perform(changesPlan: Bool = true, _ work: () async throws -> Void) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await work()
            hasBudget = true
            if changesPlan {
                notifications.post(name: .budgetDidChange, object: nil)
            }
        } catch NetworkError.httpError(404, _) {
            hasBudget = false
        } catch {
            errorMessage = error.userMessage(fallback: "Something went wrong. Please try again.".localized)
        }
    }
}
