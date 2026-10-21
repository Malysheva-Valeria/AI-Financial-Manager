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
    @State private var showingPlan = false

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
                    if let plan = viewModel.plan {
                        Button { showingPlan = true } label: {
                            HStack {
                                Image(systemName: "calendar.badge.clock")
                                Text(String(format: "Daily allowance_format".localized,
                                            plan.dailyAllowance.formatted(), plan.currency))
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .font(.footnote)
                            .foregroundColor(.appAccent)
                            .padding(.horizontal)
                            .padding(.vertical, 10)
                            .background(Color.appSurface)
                        }
                    }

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
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingPlan = true
                    } label: {
                        Label("My plan".localized, systemImage: "target")
                    }
                    .tint(.appAccent)
                }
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
            .sheet(isPresented: $showingPlan, onDismiss: { Task { await viewModel.refreshPlan() } }) {
                PlanView()
            }
        }
    }
}

// MARK: - Plan sheet

private struct PlanView: View {
    @StateObject private var viewModel = PlanViewModel()
    @Environment(\.dismiss) private var dismiss

    @State private var showingObligationAlert = false
    @State private var obligationName = ""
    @State private var obligationAmount = ""

    @State private var showingGoalSheet = false

    @State private var contributingGoal: PlanGoal?
    @State private var contributionAmount = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Color.appBackground.ignoresSafeArea()

                if !viewModel.hasBudget {
                    Text("Create a budget first to build your plan.".localized)
                        .foregroundColor(.appTextSecondary)
                        .multilineTextAlignment(.center)
                        .padding()
                } else if let plan = viewModel.plan {
                    ScrollView {
                        VStack(spacing: 16) {
                            allowanceCard(plan)
                            if let error = viewModel.errorMessage {
                                Text(error).font(.footnote).foregroundColor(.red)
                            }
                            if let cash = plan.cash, cash.withdrawnThisPeriod > 0 || cash.onHand > 0 {
                                cashCard(cash, currency: plan.currency)
                            }
                            obligationsSection(plan)
                            goalsSection(plan)
                        }
                        .padding()
                    }
                } else {
                    ProgressView().tint(.appAccent)
                }
            }
            .navigationTitle("My plan".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appSurface, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close".localized) { dismiss() }.tint(.appAccent)
                }
            }
            .alert("Add obligation".localized, isPresented: $showingObligationAlert) {
                TextField("Name (e.g. Rent)".localized, text: $obligationName)
                TextField("Amount per month".localized, text: $obligationAmount).keyboardType(.decimalPad)
                Button("Cancel".localized, role: .cancel) {}
                Button("Save".localized) {
                    let (n, a) = (obligationName, obligationAmount)
                    Task { await viewModel.addObligation(name: n, amountText: a) }
                }
            }
            .alert("Add to goal".localized, isPresented: Binding(
                get: { contributingGoal != nil },
                set: { if !$0 { contributingGoal = nil } }
            )) {
                TextField("Amount".localized, text: $contributionAmount).keyboardType(.decimalPad)
                Button("Cancel".localized, role: .cancel) {}
                Button("Save".localized) {
                    if let goal = contributingGoal {
                        let a = contributionAmount
                        Task { await viewModel.contribute(to: goal, amountText: a) }
                    }
                }
            }
            .sheet(isPresented: $showingGoalSheet) {
                AddGoalSheet { name, target, deadline in
                    Task { await viewModel.addGoal(name: name, targetText: target, deadline: deadline) }
                }
            }
        }
        .task { await viewModel.load() }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appSurface)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.appBorder, lineWidth: 1))
    }

    private func allowanceCard(_ plan: PersonalPlan) -> some View {
        card {
            Text("You can spend per day".localized)
                .font(.subheadline).foregroundColor(.appTextSecondary)
            Text("\(plan.dailyAllowance.formatted()) \(plan.currency)")
                .font(.system(size: 34, weight: .bold)).foregroundColor(.white)
            Text(String(format: "Days left_format".localized, plan.daysLeft, plan.remainingPool.formatted(), plan.currency))
                .font(.footnote).foregroundColor(.appTextSecondary)
            if let warning = statusMessage(plan.status) {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundColor(.appAccent)
            }
        }
    }

    private func cashCard(_ cash: CashSummary, currency: String) -> some View {
        card {
            Label("Cash".localized, systemImage: "banknote").font(.headline).foregroundColor(.white)
            Text(String(format: "Cash on hand_format".localized, cash.onHand.formatted(), currency))
                .font(.subheadline).foregroundColor(.white)
            if cash.unloggedThisPeriod > 0 {
                Text(String(format: "Cash unlogged_format".localized, cash.unloggedThisPeriod.formatted(), currency))
                    .font(.footnote).foregroundColor(.appAccent)
            }
        }
    }

    private func statusMessage(_ status: PersonalPlan.Status) -> String? {
        switch status {
        case .onTrack: return nil
        case .overspent: return "You have overspent this month's limit.".localized
        case .goalsTooAggressive: return "Your goals are too ambitious: contributions were reduced.".localized
        case .obligationsExceedIncome: return "Your obligations exceed your income.".localized
        }
    }

    private func obligationsSection(_ plan: PersonalPlan) -> some View {
        card {
            HStack {
                Text("Fixed obligations".localized).font(.headline).foregroundColor(.white)
                Spacer()
                Button { obligationName = ""; obligationAmount = ""; showingObligationAlert = true } label: {
                    Image(systemName: "plus.circle.fill")
                }.tint(.appAccent)
            }
            if plan.obligations.isEmpty {
                Text("Rent, utilities, loans — add what you must pay every month.".localized)
                    .font(.footnote).foregroundColor(.appTextSecondary)
            }
            ForEach(plan.suggestedObligations) { s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.name.capitalized).foregroundColor(.white)
                        Text("Looks like a regular payment".localized)
                            .font(.caption).foregroundColor(.appTextSecondary)
                    }
                    Spacer()
                    Text("\(s.amount.formatted()) \(plan.currency)").foregroundColor(.appTextSecondary)
                    Button {
                        Task { await viewModel.addObligation(name: s.name.capitalized, amountText: "\(s.amount)") }
                    } label: { Image(systemName: "plus.circle") }.tint(.appAccent)
                }
                .font(.subheadline)
            }
            ForEach(plan.obligations) { o in
                HStack {
                    Text(o.name).foregroundColor(.white)
                    Spacer()
                    Text("\(o.amount.formatted()) \(plan.currency)").foregroundColor(.appTextSecondary)
                    Button(role: .destructive) { Task { await viewModel.deleteObligation(o) } } label: {
                        Image(systemName: "trash")
                    }.tint(.appTextSecondary)
                }
                .font(.subheadline)
            }
        }
    }

    private func goalsSection(_ plan: PersonalPlan) -> some View {
        card {
            HStack {
                Text("Goals".localized).font(.headline).foregroundColor(.white)
                Spacer()
                Button { showingGoalSheet = true } label: { Image(systemName: "plus.circle.fill") }.tint(.appAccent)
            }
            if plan.goals.isEmpty {
                Text("Saving for a vacation or a gadget? Add a goal or tell the advisor in chat.".localized)
                    .font(.footnote).foregroundColor(.appTextSecondary)
            }
            ForEach(plan.goals) { g in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(g.name).foregroundColor(.white)
                        Spacer()
                        Text("\(g.savedAmount.formatted()) / \(g.targetAmount.formatted()) \(plan.currency)")
                            .foregroundColor(.appTextSecondary)
                    }
                    ProgressView(value: g.progress).tint(.appAccent)
                    Text(String(format: "Set aside_format".localized, g.monthlyContribution.formatted(), plan.currency))
                        .font(.footnote).foregroundColor(.appTextSecondary)
                    if let date = g.realisticDate {
                        Label(String(format: "Forecast_format".localized, date),
                              systemImage: g.onPace == false ? "exclamationmark.triangle" : "chart.line.uptrend.xyaxis")
                            .font(.footnote)
                            .foregroundColor(g.onPace == false ? .appAccent : .appTextSecondary)
                    } else if plan.avgMonthlySurplus != nil, g.progress < 1 {
                        Label("No savings pace yet".localized, systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundColor(.appAccent)
                    }
                    if !g.feasible, let by = g.achievableBy {
                        Text(String(format: "Reached by_format".localized, by))
                            .font(.footnote).foregroundColor(.appAccent)
                    }
                    HStack {
                        Button("Add to goal".localized) { contributionAmount = ""; contributingGoal = g }
                            .font(.footnote).tint(.appAccent)
                        Spacer()
                        Button(role: .destructive) { Task { await viewModel.deleteGoal(g) } } label: {
                            Image(systemName: "trash")
                        }.tint(.appTextSecondary)
                    }
                }
                .font(.subheadline)
                .padding(.vertical, 4)
            }
        }
    }
}

private struct AddGoalSheet: View {
    let onSave: (String, String, Date?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var target = ""
    @State private var hasDeadline = true
    @State private var deadline = Calendar.current.date(byAdding: .month, value: 3, to: Date()) ?? Date()

    var body: some View {
        NavigationStack {
            Form {
                TextField("Goal name (e.g. Vacation)".localized, text: $name)
                TextField("Target amount".localized, text: $target).keyboardType(.decimalPad)
                Toggle("Deadline".localized, isOn: $hasDeadline)
                if hasDeadline {
                    DatePicker("Deadline".localized, selection: $deadline, in: Date().addingTimeInterval(86400)..., displayedComponents: .date)
                }
            }
            .navigationTitle("New goal".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel".localized) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save".localized) {
                        onSave(name, target, hasDeadline ? deadline : nil)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || PlanViewModel.parseAmount(target) == nil)
                }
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
