//
//  AdvisorView.swift
//  Pet-IOS-Project
//
//  AI Advisor Chat Screen - Monochrome
//

import SwiftUI

@MainActor
struct AdvisorView: View {
    @StateObject private var viewModel: AdvisorViewModel
    @FocusState private var inputFocused: Bool

    init() {
        _viewModel = StateObject(wrappedValue: AdvisorViewModel())
    }

    init(viewModel: AdvisorViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: "#000000")
                    .ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // Messages
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(viewModel.messages) { message in
                                    ChatBubble(message: message)
                                        .id(message.id)
                                }
                                
                                if viewModel.isLoading {
                                    HStack {
                                        ProgressView()
                                            .tint(Color(hex: "#A8A8A8"))
                                        Text("Thinking...")
                                            .font(.caption)
                                            .foregroundColor(Color(hex: "#A8A8A8"))
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal)
                                }
                            }
                            .padding()
                        }
                        .onChange(of: viewModel.messages.count) {
                            if let lastMessage = viewModel.messages.last {
                                withAnimation {
                                    proxy.scrollTo(lastMessage.id, anchor: .bottom)
                                }
                            }
                        }
                    }
                    
                    // Input
                    HStack(spacing: 12) {
                        TextField("Ask me anything...", text: $viewModel.inputText, axis: .vertical)
                            .lineLimit(1...4)
                            .padding(12)
                            .background(Color(hex: "#202020"))
                            .foregroundColor(.white)
                            .cornerRadius(20)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20)
                                    .stroke(Color(hex: "#383838"), lineWidth: 1)
                            )
                            .focused($inputFocused)
                        
                        Button(action: {
                            Task {
                                await viewModel.sendMessage()
                            }
                        }) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title2)
                                .foregroundColor(viewModel.inputText.isEmpty ? Color(hex: "#606060") : Color(hex: "#D0D0D0"))
                        }
                        .disabled(viewModel.inputText.isEmpty || viewModel.isLoading)
                    }
                    .padding()
                    .background(Color(hex: "#181818"))
                }
            }
            .navigationTitle("AI Advisor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(hex: "#181818"), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}

#if DEBUG
#Preview {
    AdvisorView(viewModel: AdvisorViewModel(useCase: MockGetAIAdviceUseCase()))
}

/// Simulates a network round-trip with a canned answer — used only by
/// SwiftUI Previews so they don't require a live backend.
final class MockGetAIAdviceUseCase: GetAIAdviceUseCaseProtocol {
    func execute(query: String) async throws -> AIAdviceResponse {
        try await Task.sleep(nanoseconds: 500_000_000)
        return AIAdviceResponse(
            advice: "That's an interesting question about '\(query)'. Generally, I recommend following the 50/30/20 rule: 50% for needs, 30% for wants, and 20% for savings."
        )
    }
}
#endif
