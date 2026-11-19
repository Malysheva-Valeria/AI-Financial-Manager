//
//  BudgetView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct BudgetView: View {
    @StateObject private var viewModel = BudgetViewModel()
    @State private var showingStats = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: "#000000").ignoresSafeArea()

                if viewModel.isLoading && viewModel.budget == nil {
                    ProgressView()
                        .tint(Color(hex: "#D0D0D0"))
                        .scaleEffect(1.5)
                } else if let loadError = viewModel.loadError, viewModel.budget == nil {
                    ErrorStateView(message: loadError) { await viewModel.load() }
                } else if !viewModel.hasBudget {
                    BudgetSetupSection(viewModel: viewModel)
                } else {
                    BudgetOverviewSection(viewModel: viewModel)
                }
            }
            .navigationTitle("Budget")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Color(hex: "#181818"), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingStats = true } label: {
                        Label("Statistics".localized, systemImage: "chart.bar.xaxis")
                    }
                    .tint(.appAccent)
                }
            }
            .sheet(isPresented: $showingStats) { StatsView() }
            .navigationDestination(for: BudgetCategory.self) { category in
                CategoryTransactionsView(budgetViewModel: viewModel, category: category)
            }
        }
        .task { await viewModel.load() }
        .onReceive(NotificationCenter.default.publisher(for: .transactionsDidChange)) { _ in
            Task { await viewModel.load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .budgetDidChange)) { _ in
            Task { await viewModel.load() }
        }
    }
}

// MARK: - Budget Overview

private struct BudgetOverviewSection: View {
    @ObservedObject var viewModel: BudgetViewModel
    @State private var editingIncome = false
    @State private var editingLimits = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let message = viewModel.errorMessage {
                    InlineErrorBanner(message: message) { await viewModel.load() }
                        .padding(.horizontal)
                }
                if let budget = viewModel.budget {
                    // Income card
                    IncomeCard(income: budget.monthlyIncome) {
                        viewModel.beginIncomeEdit()
                        editingIncome = true
                    }
                    .padding(.horizontal)

                    // Category spending
                    HStack {
                        Text("Categories".localized)
                            .font(.headline)
                            .foregroundColor(.white)
                        Spacer()
                        Button {
                            viewModel.beginLimitsEdit()
                            editingLimits = true
                        } label: {
                            Label("Edit limits".localized, systemImage: "pencil")
                                .font(.subheadline)
                        }
                        .tint(.appAccent)
                    }
                    .padding(.horizontal)

                    VStack(spacing: 12) {
                        NavigationLink(value: BudgetCategory.needs) {
                            SpendingRow(
                                category: .needs,
                                allocated: budget.allocatedNeeds,
                                spent: viewModel.needsSpent,
                                color: Color(hex: "#909090")
                            )
                        }
                        .buttonStyle(.plain)
                        NavigationLink(value: BudgetCategory.wants) {
                            SpendingRow(
                                category: .wants,
                                allocated: budget.allocatedWants,
                                spent: viewModel.wantsSpent,
                                color: Color(hex: "#B0B0B0")
                            )
                        }
                        .buttonStyle(.plain)
                        NavigationLink(value: BudgetCategory.savings) {
                            SpendingRow(
                                category: .savings,
                                allocated: budget.allocatedSavings,
                                spent: viewModel.savingsSpent,
                                color: Color(hex: "#D0D0D0")
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
        }
        .refreshableLoad { await viewModel.load() }
        .sheet(isPresented: $editingIncome) {
            EditIncomeSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $editingLimits) {
            EditLimitsSheet(viewModel: viewModel)
        }
    }
}

// MARK: - Income Card

private struct IncomeCard: View {
    let income: Money
    let onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Monthly Income")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: "#A8A8A8"))
                    Text(income.formatted)
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .minimumScaleFactor(0.5).lineLimit(1)
                }
                Spacer()
                Image(systemName: "wallet.pass.fill")
                    .font(.system(size: 28))
                    .foregroundColor(Color(hex: "#D0D0D0"))
                    .accessibilityHidden(true)
            }
            .padding(20)
            .background(Color(hex: "#181818"))
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color(hex: "#383838"), lineWidth: 1)
            )
            // Pencil on the top edge: the card can be tapped to change the income.
            .overlay(alignment: .topTrailing) {
                Image(systemName: "pencil.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.black, Color(hex: "#D0D0D0"))
                    .offset(x: 6, y: -8)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Change monthly income".localized)
    }
}

// MARK: - Edit income

private struct EditIncomeSheet: View {
    @ObservedObject var viewModel: BudgetViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Monthly Income".localized, text: $viewModel.incomeEditText)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .font(.title3.weight(.semibold))
                        .onChange(of: viewModel.incomeEditText) { _, _ in viewModel.incomeEditError = nil }
                } header: {
                    // The title lives here: between Cancel and Save the bar cut it to "Змінити міс…".
                    Text("Change monthly income".localized)
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white)
                        .textCase(nil)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let error = viewModel.incomeEditError ?? viewModel.incomeEditHint {
                            Text(error).foregroundColor(.appError)
                        }
                        Text(viewModel.incomeSplitNote)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.appBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appSurface, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel".localized) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSavingIncome {
                        ProgressView()
                    } else {
                        Button("Save".localized) {
                            Task { if await viewModel.saveIncome() { dismiss() } }
                        }
                        .disabled(!viewModel.canSaveIncome)
                    }
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled(viewModel.isSavingIncome)
    }
}

// MARK: - Spending Row

private struct SpendingRow: View {
    let category: BudgetCategory
    let allocated: Money
    let spent: Money
    let color: Color

    var progress: Double {
        min(Transaction.spentShare(spent: spent.amount, of: allocated.amount), 1.0)
    }

    var isOverBudget: Bool {
        spent.amount > allocated.amount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: category.iconName)
                    .foregroundColor(color)
                Text(category.displayName)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                Spacer()
                if isOverBudget {
                    Text("Over budget!")
                        .font(.caption)
                        .foregroundColor(Color(hex: "#FF6B6B"))
                } else {
                    Text(String(format: "percent_format".localized, Int(progress * 100)))
                        .font(.caption)
                        .foregroundColor(Color(hex: "#A8A8A8"))
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(Color(hex: "#8E8E8E"))
                    .accessibilityHidden(true)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color(hex: "#383838"))
                        .frame(height: 8)
                        .cornerRadius(4)
                    Rectangle()
                        .fill(isOverBudget ? Color(hex: "#FF6B6B") : color)
                        .frame(width: geo.size.width * progress, height: 8)
                        .cornerRadius(4)
                }
            }
            .frame(height: 8)

            HStack {
                Text(String(format: "spent_format".localized, spent.formatted))
                    .font(.caption2)
                Spacer()
                Text(String(format: "budget_format".localized, allocated.formatted))
                    .font(.caption2)
            }
            .foregroundColor(Color(hex: "#8E8E8E"))
        }
        .padding(16)
        .background(Color(hex: "#181818"))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: "#383838"), lineWidth: 1)
        )
    }
}

// MARK: - Budget Setup

private struct BudgetSetupSection: View {
    @ObservedObject var viewModel: BudgetViewModel
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                VStack(spacing: 12) {
                    Image(systemName: "chart.pie.fill")
                        .font(.system(size: 56))
                        .foregroundColor(Color(hex: "#505050"))

                    Text("Set Up Your Budget")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.white)

                    Text("Enter your monthly income and we'll apply the 50/30/20 rule automatically.")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: "#A8A8A8"))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.top, 40)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Monthly Income (UAH)")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: "#A8A8A8"))

                    TextField("e.g. 25000", text: $viewModel.incomeText)
                        .keyboardType(.decimalPad)
                        .font(.title3)
                        .foregroundColor(.white)
                        .focused($focused)
                        .padding()
                        .background(Color(hex: "#181818"))
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color(hex: "#383838"), lineWidth: 1)
                        )
                }
                .padding(.horizontal)

                if let error = viewModel.createError {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(Color(hex: "#FF6B6B"))
                        .padding(.horizontal)
                }

                Button(action: {
                    focused = false
                    Task { await viewModel.createBudget() }
                }) {
                    if viewModel.isCreating {
                        ProgressView()
                            .tint(.black)
                    } else {
                        Text("Create Budget")
                            .fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color(hex: "#D0D0D0"))
                .foregroundColor(.black)
                .cornerRadius(12)
                .padding(.horizontal)
                .disabled(viewModel.incomeText.isEmpty || viewModel.isCreating)
                .opacity(viewModel.incomeText.isEmpty ? 0.4 : 1)

                // 50/30/20 breakdown preview
                if let income = Money.parseUserAmount(viewModel.incomeText) {
                    RulePreviewCard(income: income)
                        .padding(.horizontal)
                }
            }
            .padding(.bottom, 40)
        }
        .onAppear { focused = true }
    }
}

private struct RulePreviewCard: View {
    let income: Decimal

    var needs: Decimal { (income * Decimal(0.5)).rounded(2) }
    var wants: Decimal { (income * Decimal(0.3)).rounded(2) }
    var savings: Decimal { (income * Decimal(0.2)).rounded(2) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("50/30/20 Preview")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(Color(hex: "#A8A8A8"))

            HStack {
                RuleItem(label: "Needs 50%", amount: needs, color: Color(hex: "#909090"))
                Spacer()
                RuleItem(label: "Wants 30%", amount: wants, color: Color(hex: "#B0B0B0"))
                Spacer()
                RuleItem(label: "Savings 20%", amount: savings, color: Color(hex: "#D0D0D0"))
            }
        }
        .padding(16)
        .background(Color(hex: "#181818"))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: "#383838"), lineWidth: 1)
        )
    }
}

private struct RuleItem: View {
    let label: String
    let amount: Decimal
    let color: Color

    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            // `label` is a String, so Text would not look it up: localize explicitly.
            Text(label.localized)
                .font(.caption2)
                .foregroundColor(Color(hex: "#8E8E8E"))
            Text(String(format: "currency_amount_format".localized, amount.formatted()))
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(color)
        }
    }
}

private extension Decimal {
    func rounded(_ scale: Int) -> Decimal {
        var result = Decimal()
        var mutable = self
        NSDecimalRound(&result, &mutable, scale, .plain)
        return result
    }
}

#Preview {
    BudgetView()
}

// MARK: - One category's transactions

private struct CategoryTransactionsView: View {
    @ObservedObject var budgetViewModel: BudgetViewModel
    @StateObject private var viewModel: CategoryTransactionsViewModel
    @State private var editing: Transaction?

    init(budgetViewModel: BudgetViewModel, category: BudgetCategory) {
        self.budgetViewModel = budgetViewModel
        _viewModel = StateObject(wrappedValue: CategoryTransactionsViewModel(category: category))
    }

    private var category: BudgetCategory { viewModel.category }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            if let loadError = viewModel.loadError, viewModel.transactions.isEmpty {
                ErrorStateView(message: loadError) { await viewModel.load() }
            } else {
                List {
                    Section { summary }
                        .listRowBackground(Color.appSurface)

                    if let message = viewModel.errorMessage {
                        Section {
                            InlineErrorBanner(message: message) { await viewModel.load() }
                        }
                        .listRowBackground(Color.clear)
                    }

                    Section {
                        if !viewModel.hasLoaded {
                            HStack { Spacer(); ProgressView().tint(.appAccent); Spacer() }
                                .listRowBackground(Color.clear)
                        } else if viewModel.isEmpty {
                            Text("No spending in this category yet".localized)
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 24)
                                .listRowBackground(Color.clear)
                        } else {
                            ForEach(viewModel.transactions) { tx in
                                TransactionRowView(transaction: tx)
                                    .contentShape(Rectangle())
                                    .onTapGesture { editing = tx }
                                    .onAppear { Task { await viewModel.loadMoreIfNeeded(current: tx) } }
                                    .listRowBackground(Color.clear)
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityHint("Edit transaction".localized)
                            }
                            if viewModel.isLoadingMore {
                                HStack { Spacer(); ProgressView().tint(.appAccent); Spacer() }
                                    .listRowBackground(Color.clear)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .refreshableLoad { await viewModel.load() }
            }
        }
        .navigationTitle(category.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appSurface, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task { if !viewModel.hasLoaded { await viewModel.load() } }
        // Edited here or anywhere else: the list follows.
        .onReceive(NotificationCenter.default.publisher(for: .transactionsDidChange)) { _ in
            Task { await viewModel.load() }
        }
        .sheet(item: $editing) { tx in
            EditTransactionView(transaction: tx) { updated in
                await viewModel.update(updated)
            }
        }
    }

    /// "Spent X of Y" with the same bar as the Budget tab (from the Budget tab's figures, which
    /// cover the whole month, not just the pages loaded here).
    @ViewBuilder
    private var summary: some View {
        let spent = budgetViewModel.spentFor(category)
        let allocated = budgetViewModel.allocated(category) ?? Money.zero()
        let share = Transaction.spentShare(spent: spent.amount, of: allocated.amount)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(spent.formatted)
                    .font(.title2.weight(.bold))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(String(format: "of_budget_format".localized, allocated.formatted))
                    .font(.subheadline)
                    .foregroundColor(.appTextSecondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                Text(String(format: "percent_format".localized, Int((share * 100).rounded())))
                    .font(.caption)
                    .foregroundColor(share > 1 ? Color(hex: "#FF6B6B") : .appTextSecondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: "#383838"))
                    Capsule().fill(share > 1 ? Color(hex: "#FF6B6B") : Color.appAccent)
                        .frame(width: geo.size.width * min(share, 1))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Edit category limits

private struct EditLimitsSheet: View {
    @ObservedObject var viewModel: BudgetViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: BudgetCategory?

    private var currency: String { viewModel.budget?.monthlyIncome.currency ?? "UAH" }
    private func money(_ value: Decimal) -> String { Money(amount: value, currency: currency).formatted }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field(.needs, text: $viewModel.needsLimitText)
                    field(.wants, text: $viewModel.wantsLimitText)
                    field(.savings, text: $viewModel.savingsLimitText)
                } header: {
                    Text("Category limits".localized)
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white)
                        .textCase(nil)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let total = viewModel.limitsTotal, let income = viewModel.budget?.monthlyIncome.amount {
                            Text(String(format: "limits_total_format".localized, money(total), money(income)))
                        }
                        balanceLine
                        if let error = viewModel.limitsError {
                            Text(error).foregroundColor(Color(hex: "#FF6B6B"))
                        }
                    }
                    .font(.footnote)
                }

                Section {
                    Button {
                        viewModel.resetLimitsToStandard()
                    } label: {
                        Label("Reset to 50/30/20".localized, systemImage: "arrow.counterclockwise")
                    }
                    .tint(.appAccent)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appSurface, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel".localized) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSavingLimits {
                        ProgressView()
                    } else {
                        Button("Save".localized) {
                            Task { if await viewModel.saveLimits() { dismiss() } }
                        }
                        .disabled(!viewModel.canSaveLimits)
                    }
                }
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(viewModel.isSavingLimits)
    }

    private func field(_ category: BudgetCategory, text: Binding<String>) -> some View {
        HStack {
            Image(systemName: category.iconName)
                .foregroundColor(.appTextSecondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(category.displayName)
                .foregroundColor(.white)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focused, equals: category)
                .font(.body.monospacedDigit())
                .frame(maxWidth: 160)
                .onChange(of: text.wrappedValue) { _, _ in viewModel.limitsError = nil }
                .accessibilityLabel(category.displayName)
        }
    }

    /// What is left to share out, or how much is too much (red); nothing while a field is invalid.
    @ViewBuilder
    private var balanceLine: some View {
        switch viewModel.limitsBalance {
        case .balanced:
            Label("Fully allocated".localized, systemImage: "checkmark.circle.fill")
                .foregroundColor(.appTextSecondary)
        case .leftToAllocate(let rest):
            Text(String(format: "left_to_allocate_format".localized, money(rest)))
                .foregroundColor(.white)
        case .over(let excess):
            Text(String(format: "over_allocated_format".localized, money(excess)))
                .foregroundColor(Color(hex: "#FF6B6B"))
        case .invalid:
            Text("Each limit: 0 or more, up to 2 decimals.".localized)
                .foregroundColor(.appTextSecondary)
        }
    }
}
