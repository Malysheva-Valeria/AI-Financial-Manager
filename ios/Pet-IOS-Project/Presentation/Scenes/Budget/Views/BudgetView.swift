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
        }
        .task { await viewModel.load() }
        .onReceive(NotificationCenter.default.publisher(for: .transactionsDidChange)) { _ in
            Task { await viewModel.load() }
        }
    }
}

// MARK: - Budget Overview

private struct BudgetOverviewSection: View {
    @ObservedObject var viewModel: BudgetViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let message = viewModel.errorMessage {
                    InlineErrorBanner(message: message) { await viewModel.load() }
                        .padding(.horizontal)
                }
                if let budget = viewModel.budget {
                    // Income card
                    IncomeCard(income: budget.monthlyIncome)
                        .padding(.horizontal)

                    // Category spending
                    VStack(spacing: 12) {
                        SpendingRow(
                            category: .needs,
                            allocated: budget.allocatedNeeds,
                            spent: viewModel.needsSpent,
                            color: Color(hex: "#909090")
                        )
                        SpendingRow(
                            category: .wants,
                            allocated: budget.allocatedWants,
                            spent: viewModel.wantsSpent,
                            color: Color(hex: "#B0B0B0")
                        )
                        SpendingRow(
                            category: .savings,
                            allocated: budget.allocatedSavings,
                            spent: viewModel.savingsSpent,
                            color: Color(hex: "#D0D0D0")
                        )
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
        }
        .refreshableLoad { await viewModel.load() }
    }
}

// MARK: - Income Card

private struct IncomeCard: View {
    let income: Money

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Monthly Income")
                    .font(.subheadline)
                    .foregroundColor(Color(hex: "#A8A8A8"))
                Text(income.formatted)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
            }
            Spacer()
            Image(systemName: "wallet.pass.fill")
                .font(.system(size: 28))
                .foregroundColor(Color(hex: "#D0D0D0"))
        }
        .padding(20)
        .background(Color(hex: "#181818"))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(hex: "#383838"), lineWidth: 1)
        )
    }
}

// MARK: - Spending Row

private struct SpendingRow: View {
    let category: BudgetCategory
    let allocated: Money
    let spent: Money
    let color: Color

    var progress: Double {
        guard allocated.amount > 0 else { return 0 }
        let a = Double(truncating: allocated.amount as NSDecimalNumber)
        let s = Double(truncating: spent.amount as NSDecimalNumber)
        return min(s / a, 1.0)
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
            Text(label)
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
