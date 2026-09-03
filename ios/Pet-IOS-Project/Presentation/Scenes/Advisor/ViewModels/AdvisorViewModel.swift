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