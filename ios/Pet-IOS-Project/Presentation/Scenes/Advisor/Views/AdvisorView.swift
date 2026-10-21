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
    @State private var showingPurchaseCheck = false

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
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingPurchaseCheck = true
                    } label: {
                        Label("Can I afford it?".localized, systemImage: "checkmark.shield")
                    }
                    .tint(.appAccent)
                }
            }
            .sheet(isPresented: $showingPurchaseCheck) {
                PurchaseCheckView()
            }
        }
    }
}

// MARK: - Purchase check sheet

private struct PurchaseCheckView: View {
    @StateObject private var viewModel = PurchaseCheckViewModel()
    @Environment(\.dismiss) private var dismiss
    @FocusState private var amountFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Color.appBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        Text("Enter the price of something you want to buy and see how it affects your monthly 'wants' budget.".localized)
                            .font(.subheadline)
                            .foregroundColor(.appTextSecondary)
                            .multilineTextAlignment(.center)

                        TextField("Amount".localized, text: $viewModel.amountText)
                            .keyboardType(.decimalPad)
                            .focused($amountFocused)
                            .padding(14)
                            .background(Color.appSurface)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appBorder, lineWidth: 1))

                        Button {
                            amountFocused = false
                            Task { await viewModel.check() }
                        } label: {
                            if viewModel.isLoading {
                                ProgressView().tint(.appBackground)
                            } else {
                                Text("Check".localized)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .background(Color.appAccent.opacity(viewModel.parsedAmount == nil ? 0.4 : 1))
                        .foregroundColor(.appBackground)
                        .cornerRadius(12)
                        .disabled(viewModel.parsedAmount == nil || viewModel.isLoading)

                        if let error = viewModel.errorMessage {
                            Text(error)
                                .font(.footnote)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                        }

                        if let result = viewModel.result {
                            PurchaseResultCard(result: result)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Can I afford it?".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appSurface, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close".localized) { dismiss() }.tint(.appAccent)
                }
            }
        }
    }
}

private struct PurchaseResultCard: View {
    let result: PurchaseCheck

    private var icon: String {
        switch result.verdict {
        case .ok: return "checkmark.circle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .notRecommended: return "xmark.octagon.fill"
        }
    }

    private var title: String {
        switch result.verdict {
        case .ok: return "Go ahead".localized
        case .caution: return "Possible, but be careful".localized
        case .notRecommended: return "Not recommended".localized
        }
    }

    private var explanation: String {
        switch result.verdict {
        case .ok:
            return "This fits within today's safe-to-spend limit.".localized
        case .caution:
            return "It fits this month's budget but lowers your daily limit.".localized
        case .notRecommended:
            return "This is more than your remaining 'wants' budget for the month.".localized
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundColor(.appAccent)
            Text(title)
                .font(.headline)
                .foregroundColor(.white)
            Text(explanation)
                .font(.subheadline)
                .foregroundColor(.appTextSecondary)
                .multilineTextAlignment(.center)

            Divider().background(Color.appBorder)

            row("Daily limit now".localized, "\(result.dailyBefore.amount.formatted()) \(result.dailyBefore.currency)")
            row("Daily limit after".localized, "\(result.dailyAfter.amount.formatted()) \(result.dailyAfter.currency)")
            row("Wants left after".localized, "\(result.remainingWantsAfter.amount.formatted()) \(result.remainingWantsAfter.currency)")
            row("Days left".localized, "\(result.daysLeft)")
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color.appSurface)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.appBorder, lineWidth: 1))
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundColor(.appTextSecondary)
            Spacer()
            Text(value).foregroundColor(.white)
        }
        .font(.subheadline)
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
