//
//  DashboardView.swift
//  Pet-IOS-Project
//
//  Monochrome Dashboard
//

import SwiftUI

struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()
    @State private var showAllTransactions = false
    @Environment(\.customTabBarInset) private var tabBarInset
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: "#000000")
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        if let errorMessage = viewModel.errorMessage {
                            InlineErrorBanner(message: errorMessage) { await viewModel.loadDashboard() }
                                .padding(.horizontal)
                        }

                        if !viewModel.hasLoaded {
                            // Skeleton while the first load runs (was "0,00 ₴ · 0 days left").
                            DashboardSkeleton()
                        } else {
                            // Safe-to-Spend Card: meaningless without a budget, so hidden then.
                            if viewModel.currentBudget != nil || viewModel.usesPlan {
                                SafeToSpendCard(
                                    amount: viewModel.safeToSpend,
                                    daysLeft: viewModel.daysLeft
                                )
                                .padding(.horizontal)
                            }

                            // Budget Overview
                            if let budget = viewModel.currentBudget {
                                BudgetOverviewCard(budget: budget, transactions: viewModel.transactions)
                                    .padding(.horizontal)
                            } else if !viewModel.hasBudget && !viewModel.budgetLoadFailed {
                                NoBudgetPrompt()
                                    .padding(.horizontal)
                            }
                        }
                        
                        // Recent Transactions
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Recent Transactions")
                                    .font(.title2)
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                Spacer()
                                Button("See All") { showAllTransactions = true }
                                    .font(.subheadline)
                                    .foregroundColor(Color(hex: "#A8A8A8"))
                            }
                            .padding(.horizontal)
                            
                            if !viewModel.hasLoaded {
                                EmptyView()   // skeleton above covers the first load
                            } else if viewModel.transactions.isEmpty && !viewModel.transactionsLoadFailed {
                                EmptyStateView(
                                    icon: "tray",
                                    title: "No Transactions",
                                    message: "Start tracking your expenses"
                                )
                                .padding()
                            } else {
                                ForEach(viewModel.transactions.prefix(10)) { transaction in
                                    TransactionCard(transaction: transaction)
                                        .padding(.horizontal)
                                }
                            }
                        }
                        .padding(.top, 8)
                    }
                    .padding(.vertical)
                }
                .refreshableLoad { await viewModel.loadDashboard() }
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Color(hex: "#181818"), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if viewModel.canSync {
                    Button {
                        Task { await viewModel.sync() }
                    } label: {
                        if viewModel.isSyncing {
                            ProgressView()
                                .tint(Color(hex: "#D0D0D0"))
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundColor(Color(hex: "#D0D0D0"))
                        }
                    }
                    .disabled(viewModel.isSyncing)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let msg = viewModel.syncMessage {
                    Text(msg)
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color(hex: "#282828"))
                        .cornerRadius(20)
                        .padding(.bottom, 24 + tabBarInset)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                withAnimation { viewModel.syncMessage = nil }
                            }
                        }
                }
            }
            .animation(.easeInOut, value: viewModel.syncMessage)
        }
        .task { await viewModel.loadDashboard() }
        .onAppear { Task { await viewModel.refreshSyncAvailability() } }
        // Back from the background (FS-10): fresh figures for the day, and the widget with them.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await viewModel.reloadIfStale() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .transactionsDidChange)) { _ in
            Task { await viewModel.loadDashboard() }
        }
        // Income edited on the Budget tab or changed by the advisor chat (also refreshes the widget).
        .onReceive(NotificationCenter.default.publisher(for: .budgetDidChange)) { _ in
            Task { await viewModel.loadDashboard() }
        }
        .sheet(isPresented: $showAllTransactions) {
            NavigationStack {
                TransactionListView()
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("Close") { showAllTransactions = false }
                                .foregroundColor(Color(hex: "#A8A8A8"))
                        }
                    }
            }
        }
    }
}

// MARK: - Safe-to-Spend Card

struct SafeToSpendCard: View {
    let amount: Money
    let daysLeft: Int
    var now: Date = Date()

    /// Share of the month already behind (the API's days_left includes today). Was 30 - daysLeft
    /// over 30, off by a few percent in 31-day months and wrong in February.
    private var monthProgress: Double {
        let total = Calendar.current.range(of: .day, in: .month, for: now)?.count ?? 30
        return min(max(Double(total - daysLeft) / Double(total), 0), 1)
    }
    
    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Safe to Spend Today")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: "#A8A8A8"))
                    
                    Text(String(format: "days_left_format".localized, daysLeft))
                        .font(.caption)
                        .foregroundColor(Color(hex: "#8E8E8E"))

                    Text("After bills and goals".localized)
                        .font(.caption)
                        .foregroundColor(Color(hex: "#A8A8A8"))
                }
                
                Spacer()
                
                Image(systemName: "banknote.fill")
                    .font(.system(size: 32))
                    .foregroundColor(Color(hex: "#D0D0D0"))
            }
            
            // Amount
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(amount.formatted)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .minimumScaleFactor(0.4).lineLimit(1)
                    .foregroundColor(.white)
            }
            
            // Progress bar
            VStack(spacing: 8) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        // Background
                        Rectangle()
                            .fill(Color(hex: "#383838"))
                            .frame(height: 6)
                            .cornerRadius(3)
                        
                        // Progress
                        Rectangle()
                            .fill(Color(hex: "#D0D0D0"))
                            .frame(width: geometry.size.width * monthProgress, height: 6)
                            .cornerRadius(3)
                    }
                }
                .frame(height: 6)
                
                HStack {
                    Text("Month Progress")
                        .font(.caption)
                    Spacer()
                    Text(String(format: "percent_format".localized, Int((monthProgress * 100).rounded())))
                        .font(.caption)
                }
                .foregroundColor(Color(hex: "#A8A8A8"))
            }
        }
        .padding(24)
        .background(Color(hex: "#181818"))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(hex: "#383838"), lineWidth: 1)
        )
    }
}

// MARK: - No Budget Prompt

struct NoBudgetPrompt: View {
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "chart.pie")
                .font(.system(size: 28))
                .foregroundColor(Color(hex: "#505050"))

            VStack(alignment: .leading, spacing: 4) {
                Text("No Budget Yet")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                Text("Go to the Budget tab to set up your 50/30/20 plan.")
                    .font(.caption)
                    .foregroundColor(Color(hex: "#A8A8A8"))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#181818"))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: "#383838"), lineWidth: 1)
        )
    }
}

// MARK: - Budget Overview Card

struct BudgetOverviewCard: View {
    let budget: Budget
    let transactions: [Transaction]

    /// Real expenses per category inside the budget period (inclusive, by calendar day).
    private func spent(_ category: BudgetCategory) -> Money {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: budget.periodStartDate)
        let end = calendar.startOfDay(for: budget.periodEndDate)
        let total = transactions
            .filter {
                let day = calendar.startOfDay(for: $0.transactionDate)
                return day >= start && day <= end
            }
            .spent(in: category)
        return Money(amount: total, currency: budget.monthlyIncome.currency)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Budget Overview")
                .font(.headline)
                .foregroundColor(.white)
            
            // 50/30/20 Progress Bars (Grayscale)
            VStack(spacing: 12) {
                BudgetCategoryRow(
                    category: .needs,
                    allocated: budget.allocatedNeeds,
                    spent: spent(.needs),
                    color: Color(hex: "#909090")
                )
                
                BudgetCategoryRow(
                    category: .wants,
                    allocated: budget.allocatedWants,
                    spent: spent(.wants),
                    color: Color(hex: "#B0B0B0")
                )
                
                BudgetCategoryRow(
                    category: .savings,
                    allocated: budget.allocatedSavings,
                    spent: spent(.savings),
                    color: Color(hex: "#D0D0D0")
                )
            }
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

struct BudgetCategoryRow: View {
    let category: BudgetCategory
    let allocated: Money
    let spent: Money
    let color: Color
    
    var progress: Double {
        min(Transaction.spentShare(spent: spent.amount, of: allocated.amount), 1.0)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: category.iconName)
                    .foregroundColor(color)
                Text(category.displayName)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                Spacer()
                Text(String(format: "percent_format".localized, Int(progress * 100)))
                    .font(.caption)
                    .foregroundColor(Color(hex: "#A8A8A8"))
            }
            
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color(hex: "#383838"))
                        .frame(height: 8)
                        .cornerRadius(4)
                    
                    Rectangle()
                        .fill(color)
                        .frame(width: geometry.size.width * progress, height: 8)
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
    }
}

// MARK: - Transaction Card

struct TransactionCard: View {
    let transaction: Transaction
    
    var body: some View {
        HStack(spacing: 12) {
            // Icon (grayscale)
            Circle()
                .fill(Color(hex: transaction.type == .income ? "#505050" : "#303030"))
                .frame(width: 50, height: 50)
                .overlay(
                    Image(systemName: transaction.source.iconName)
                        .foregroundColor(Color(hex: transaction.type == .income ? "#B0B0B0" : "#808080"))
                        .font(.title3)
                )
            
            // Details
            VStack(alignment: .leading, spacing: 4) {
                Text(transaction.displayTitle)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .lineLimit(2)
                
                Text(transaction.transactionDate, style: .date)
                    .font(.caption)
                    .foregroundColor(Color(hex: "#A8A8A8"))
            }
            
            Spacer()
            
            // Amount (grayscale)
            Text(transaction.signedDisplayAmount)
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundColor(Color(hex: transaction.type == .income ? "#B0B0B0" : "#808080"))
        }
        .padding()
        .background(Color(hex: "#181818"))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: "#383838"), lineWidth: 1)
        )
    }
}


#Preview {
    DashboardView()
}

// MARK: - Loading skeleton

/// Placeholder layout shown until the first load completes (redacted real cards, no fake zeros).
private struct DashboardSkeleton: View {
    private static let sampleBudget = Budget(
        monthlyIncome: Money(amount: 25000, currency: "UAH"),
        allocatedNeeds: Money(amount: 12500, currency: "UAH"),
        allocatedWants: Money(amount: 7500, currency: "UAH"),
        allocatedSavings: Money(amount: 5000, currency: "UAH"),
        periodStartDate: Date(), periodEndDate: Date()
    )

    var body: some View {
        VStack(spacing: 24) {
            SafeToSpendCard(amount: Money(amount: 1000, currency: "UAH"), daysLeft: 10)
            BudgetOverviewCard(budget: Self.sampleBudget, transactions: [])
        }
        .padding(.horizontal)
        .redacted(reason: .placeholder)
        .opacity(0.6)
        .accessibilityLabel("Loading".localized)
        .accessibilityElement(children: .ignore)
    }
}
