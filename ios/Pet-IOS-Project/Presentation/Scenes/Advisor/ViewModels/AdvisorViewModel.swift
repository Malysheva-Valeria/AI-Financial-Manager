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
    // MARK: - Published Properties
    
    @Published var messages: [ChatMessage] = []
    @Published var inputText: String = ""
    @Published var isLoading: Bool = false
    
    // MARK: - Use Case

    private let getAIAdviceUseCase: GetAIAdviceUseCaseProtocol

    convenience init() {
        self.init(useCase: GetAIAdviceUseCase())
    }

    init(useCase: GetAIAdviceUseCaseProtocol) {
        self.getAIAdviceUseCase = useCase
        // Welcome message
        messages.append(ChatMessage(
            content: "Hi! I'm your AI financial advisor. Ask me about purchases or spending decisions!",
            isUser: false,
            timestamp: Date()
        ))
    }
    
    // MARK: - Actions
    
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
            
            // Add AI response
            messages.append(ChatMessage(
                content: response.advice,
                isUser: false,
                timestamp: Date()
            ))
        } catch {
            // Add error message
            messages.append(ChatMessage(
                content: "Sorry, I couldn't process your request. Please try again.",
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
        let normalized = amountText
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized), value > 0 else { return nil }
        return value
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
