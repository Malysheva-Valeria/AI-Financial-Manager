// Advisor chat screen.

import SwiftUI

@MainActor
struct AdvisorView: View {
    @StateObject private var viewModel: AdvisorViewModel
    @FocusState private var inputFocused: Bool
    @State private var showingPurchaseCheck = false
    @State private var showingPlan = false
    /// "?" in the header: the command chips above the input, also in a chat that has messages.
    @State private var showingPrompts = false
    @State private var confirmingClear = false
    @Environment(\.customTabBarInset) private var tabBarInset

    /// Templates end at the amount slot, so focusing puts the cursor there.
    private func use(_ prompt: ChatPrompt) {
        viewModel.usePrompt(prompt)
        showingPrompts = false
        inputFocused = true
    }

    init() {
        _viewModel = StateObject(wrappedValue: AdvisorViewModel())
    }

    init(viewModel: AdvisorViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                BurgundyGlowBackground()
                
                VStack(spacing: 0) {
                    if let plan = viewModel.plan {
                        Button { showingPlan = true } label: {
                            HStack {
                                Image(systemName: "calendar.badge.clock")
                                Text(String(format: "Daily allowance_format".localized,
                                            Money(amount: plan.dailyAllowance, currency: plan.currency).formatted))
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
                                if viewModel.hasEarlierMessages {
                                    Button("Load earlier messages") {
                                        Task { await viewModel.loadEarlierMessages() }
                                    }
                                    .font(.footnote)
                                    .foregroundColor(.appAccent)
                                }

                                ForEach(viewModel.messages) { message in
                                    ChatBubble(message: message)
                                        .id(message.id)
                                }

                                if viewModel.isEmptyChat && !showingPrompts {
                                    PromptChips(onPick: use)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                
                                if viewModel.isLoading {
                                    HStack {
                                        ProgressView()
                                            .tint(Color.appTextSecondary)
                                        Text("Thinking...")
                                            .font(.caption)
                                            .foregroundColor(Color.appTextSecondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal)
                                }
                            }
                            .padding()
                        }
                        // The tab bar is hidden while the keyboard is up, so there must be a way
                        // to put it away: drag the messages or tap them.
                        .scrollDismissesKeyboard(.interactively)
                        .onTapGesture { inputFocused = false }
                        .onChange(of: viewModel.messages.count) {
                            if let lastMessage = viewModel.messages.last {
                                withAnimation {
                                    proxy.scrollTo(lastMessage.id, anchor: .bottom)
                                }
                            }
                        }
                        .onChange(of: inputFocused) { _, focused in
                            // Keep the latest answer visible above the keyboard.
                            guard focused, let lastMessage = viewModel.messages.last else { return }
                            withAnimation { proxy.scrollTo(lastMessage.id, anchor: .bottom) }
                        }
                    }
                    
                    if showingPrompts {
                        // Sits right above the input, so the keyboard and tab bar never cover it.
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(ChatPrompt.all) { PromptChip(prompt: $0, onPick: use) }
                            }
                            .padding(.horizontal)
                        }
                        .padding(.vertical, 8)
                        .background(Color.appSurface)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // Input
                    HStack(spacing: 12) {
                        TextField("Ask me anything...", text: $viewModel.inputText, axis: .vertical)
                            .lineLimit(1...4)
                            .padding(12)
                            .background(Color.appInputBackground)
                            .foregroundColor(.white)
                            .cornerRadius(20)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20)
                                    .stroke(Color.appBorder, lineWidth: 1)
                            )
                            .focused($inputFocused)
                        
                        Button(action: {
                            Task {
                                await viewModel.sendMessage()
                            }
                        }) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title2)
                                .foregroundColor(viewModel.inputText.isEmpty ? Color.appTextTertiary : Color.appAccent)
                        }
                        .disabled(viewModel.inputText.isEmpty || viewModel.isLoading)
                        .accessibilityLabel("Send message".localized)
                    }
                    .padding()
                    .padding(.bottom, tabBarInset)   // stays above the app's tab bar
                    .background(Color.appSurface)
                }
            }
            .navigationTitle("AI Advisor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            showingPlan = true
                        } label: {
                            Label("My plan".localized, systemImage: "target")
                        }
                        Button(role: .destructive) {
                            confirmingClear = true
                        } label: {
                            Label("Clear conversation".localized, systemImage: "trash")
                        }
                        .disabled(viewModel.isEmptyChat && !viewModel.hasEarlierMessages)
                    } label: {
                        Label("My plan".localized, systemImage: "target")
                    }
                    .tint(.appAccent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showingPrompts.toggle() }
                    } label: {
                        Label("What can I ask?".localized, systemImage: "questionmark.circle")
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
            .confirmationDialog("Clear the whole conversation?".localized, isPresented: $confirmingClear,
                                titleVisibility: .visible) {
                Button("Clear conversation".localized, role: .destructive) {
                    Task { await viewModel.clearHistory() }
                }
            }
            .task { await viewModel.loadHistory() }
            // Income edited on the Budget tab: the allowance strip above the chat follows.
            .onReceive(NotificationCenter.default.publisher(for: .budgetDidChange)) { _ in
                if viewModel.plan != nil { Task { await viewModel.refreshPlan() } }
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

    private enum PendingDeletion: Identifiable {
        case obligation(PlanObligation), goal(PlanGoal)
        var id: String {
            switch self {
            case .obligation(let o): return "o\(o.id)"
            case .goal(let g): return "g\(g.id)"
            }
        }
        var name: String {
            switch self {
            case .obligation(let o): return o.name
            case .goal(let g): return g.name
            }
        }
    }
    @State private var pendingDeletion: PendingDeletion?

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
                } else if let error = viewModel.errorMessage {
                    // First load failed.
                    ErrorStateView(message: error) { await viewModel.load() }
                } else {
                    ProgressView().tint(.appAccent)
                }
            }
            .confirmationDialog(
                String(format: "delete_plan_item_format".localized, pendingDeletion?.name ?? ""),
                isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
                titleVisibility: .visible,
                presenting: pendingDeletion
            ) { item in
                // The presented item, not `pendingDeletion`: dismissal may clear that first.
                Button("Delete".localized, role: .destructive) {
                    pendingDeletion = nil
                    Task {
                        switch item {
                        case .obligation(let o): await viewModel.deleteObligation(o)
                        case .goal(let g): await viewModel.deleteGoal(g)
                        }
                    }
                }
                Button("Cancel".localized, role: .cancel) { pendingDeletion = nil }
            }
            .navigationTitle("My plan".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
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
            Text("After bills and goals".localized)
                .font(.caption).foregroundColor(.appTextSecondary)
            Text(Money(amount: plan.dailyAllowance, currency: plan.currency).formatted)
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .minimumScaleFactor(0.4).lineLimit(1).foregroundColor(.white)
            Text(String(format: "Days left_format".localized, plan.daysLeft, Money(amount: plan.remainingPool, currency: plan.currency).formatted))
                .font(.footnote).foregroundColor(.appTextSecondary)
            if plan.incomeMode == .irregular {
                irregularIncomeInfo(plan)
            }
            if let warning = statusMessage(plan.status) {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundColor(.appAccent)
            }
        }
    }

    /// Irregular income: what came in, what is left from last month, and when the next money is expected.
    @ViewBuilder
    private func irregularIncomeInfo(_ plan: PersonalPlan) -> some View {
        let money = { (amount: Decimal) in Money(amount: amount, currency: plan.currency).formatted }
        Text(String(format: "Received this month_format".localized, money(plan.receivedThisPeriod ?? 0)))
            .font(.footnote).foregroundColor(.appTextSecondary)
        if let carried = plan.carriedOver, carried > 0 {
            Text(String(format: "Left from last month_format".localized, money(carried)))
                .font(.footnote).foregroundColor(.appTextSecondary)
        }
        if let rhythm = plan.incomeRhythm {
            if rhythm.overdue {
                Text("The money is later than usual: the allowance lasts until the end of the month.".localized)
                    .font(.footnote).foregroundColor(.appAccent)
            } else {
                Text(String(format: "Next money expected_format".localized,
                            Self.shortDate(rhythm.nextExpected), money(rhythm.typicalAmount)))
                    .font(.footnote).foregroundColor(.appTextSecondary)
            }
        } else {
            Text("After a few payments I'll learn when your money usually comes.".localized)
                .font(.caption).foregroundColor(.appTextSecondary)
        }
    }

    private static func shortDate(_ iso: String) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: iso) else { return iso }
        return date.formatted(.dateTime.day().month(.wide))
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
        case .waitingForIncome: return "No money has come in this month yet.".localized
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
                .disabled(viewModel.isLoading)
                .accessibilityLabel("Add obligation".localized)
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
                    Text(Money(amount: s.amount, currency: plan.currency).formatted).foregroundColor(.appTextSecondary)
                    Button {
                        Task { await viewModel.addObligation(name: s.name.capitalized, amountText: "\(s.amount)") }
                    } label: { Image(systemName: "plus.circle") }.tint(.appAccent)
                    .disabled(viewModel.isLoading)
                    .accessibilityLabel(String(format: "add_named_format".localized, s.name.capitalized))
                }
                .font(.subheadline)
            }
            ForEach(plan.obligations) { o in
                HStack {
                    Text(o.name).foregroundColor(.white)
                    Spacer()
                    Text(Money(amount: o.amount, currency: plan.currency).formatted).foregroundColor(.appTextSecondary)
                    Button(role: .destructive) { pendingDeletion = .obligation(o) } label: {
                        Image(systemName: "trash")
                    }.tint(.appTextSecondary)
                    .disabled(viewModel.isLoading)
                    .accessibilityLabel(String(format: "delete_named_format".localized, o.name))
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
                    .disabled(viewModel.isLoading)
                    .accessibilityLabel("Add goal".localized)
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
                        Text("\(Money(amount: g.savedAmount, currency: plan.currency).formatted) / \(Money(amount: g.targetAmount, currency: plan.currency).formatted)")
                            .foregroundColor(.appTextSecondary)
                    }
                    ProgressView(value: g.progress).tint(.appAccent)
                    Text(String(format: "Set aside_format".localized, Money(amount: g.monthlyContribution, currency: plan.currency).formatted))
                        .font(.footnote).foregroundColor(.appTextSecondary)
                    if let date = g.realisticDate {
                        Label(String(format: "Forecast_format".localized, Self.displayDate(date)),
                              systemImage: g.onPace == false ? "exclamationmark.triangle" : "chart.line.uptrend.xyaxis")
                            .font(.footnote)
                            .foregroundColor(g.onPace == false ? .appAccent : .appTextSecondary)
                    } else if plan.avgMonthlySurplus != nil, g.progress < 1 {
                        Label("No savings pace yet".localized, systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundColor(.appAccent)
                    } else if g.progress < 1 {
                        // No transaction history yet: the realistic forecast is unknown, so show the
                        // planned date instead of nothing and say when the real one will appear.
                        if g.feasible, let planned = g.achievableBy {
                            Label(String(format: "Planned forecast_format".localized, Self.displayDate(planned)),
                                  systemImage: "calendar")
                                .font(.footnote).foregroundColor(.appTextSecondary)
                        }
                        Text("Realistic forecast needs history".localized)
                            .font(.caption2).foregroundColor(.appTextSecondary)
                    }
                    if !g.feasible, let by = g.achievableBy {
                        Text(String(format: "Reached by_format".localized, Self.displayDate(by)))
                            .font(.footnote).foregroundColor(.appAccent)
                    }
                    HStack {
                        Button("Add to goal".localized) { contributionAmount = ""; contributingGoal = g }
                            .font(.footnote).tint(.appAccent)
                        Spacer()
                        Button(role: .destructive) { pendingDeletion = .goal(g) } label: {
                            Image(systemName: "trash")
                        }.tint(.appTextSecondary)
                        .disabled(viewModel.isLoading)
                        .accessibilityLabel(String(format: "delete_named_format".localized, g.name))
                    }
                }
                .font(.subheadline)
                .padding(.vertical, 4)
            }
        }
    }
}

private extension PlanView {
    /// API "yyyy-MM-dd" date in the app language.
    static func displayDate(_ iso: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: iso) else { return iso }
        return date.formatted(date: .abbreviated, time: .omitted)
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
            .scrollContentBackground(.hidden)
            .background(Color.appBackground)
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
                        Text("Enter the price of something you want to buy and see how it changes your daily limit and what's left for the month.".localized)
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
                                ProgressView().tint(.appOnAccent)
                            } else {
                                Text("Check".localized)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .background(Color.appAccent.opacity(viewModel.parsedAmount == nil ? 0.4 : 1))
                        .foregroundColor(.appOnAccent)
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
            .toolbarBackground(Color.appBackground, for: .navigationBar)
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

    /// The server's sentence in the user's advisor tone; the app's own text only if it sent none.
    private var explanation: String {
        if !result.comment.isEmpty { return result.comment }
        switch result.verdict {
        case .ok:
            return "This fits within today's safe-to-spend limit.".localized
        case .caution:
            return "It fits this month's budget but lowers your daily limit.".localized
        case .notRecommended:
            return "This is more than you have left for the month after bills and goals.".localized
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

            row("Daily limit now".localized, result.dailyBefore.formatted)
            row("Daily limit after".localized, result.dailyAfter.formatted)
            row("Left for the month after".localized, result.remainingMonthAfter.formatted)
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
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    func execute(query: String) async throws -> AIAdviceResponse {
        try await Task.sleep(nanoseconds: 500_000_000)
        return AIAdviceResponse(
            advice: "That's an interesting question about '\(query)'. Generally, I recommend following the 50/30/20 rule: 50% for needs, 30% for wants, and 20% for savings."
        )
    }
}
#endif

// MARK: - Command chips

/// The coach's commands as chips that wrap onto several lines (empty chat, under the greeting).
private struct PromptChips: View {
    let onPick: (ChatPrompt) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Try:".localized)
                .font(.caption)
                .foregroundColor(.appTextSecondary)
            FlowLayout(spacing: 8) {
                ForEach(ChatPrompt.all) { PromptChip(prompt: $0, onPick: onPick) }
            }
        }
        .padding(.top, 4)
    }
}

private struct PromptChip: View {
    let prompt: ChatPrompt
    let onPick: (ChatPrompt) -> Void

    var body: some View {
        Button { onPick(prompt) } label: {
            Text(prompt.label)
                .font(.subheadline)
                .foregroundColor(.white)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.appInputBackground)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.appBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Puts this text into the message field".localized)
    }
}

/// Left-aligned rows that wrap when the next item does not fit.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
