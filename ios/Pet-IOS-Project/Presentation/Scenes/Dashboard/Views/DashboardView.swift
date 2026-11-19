// Dashboard screen.

import SwiftUI

struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()
    @State private var showAllTransactions = false
    @Environment(\.customTabBarInset) private var tabBarInset
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ZStack {
                BurgundyGlowBackground()
                
                ScrollView {
                    VStack(spacing: 24) {
                        if let errorMessage = viewModel.errorMessage {
                            InlineErrorBanner(message: errorMessage) { await viewModel.loadDashboard() }
                                .padding(.horizontal)
                        }

                        if !viewModel.hasLoaded {
                            // Skeleton during the first load.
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
                                    .font(.title3)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                Spacer()
                                Button("See All") { showAllTransactions = true }
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.appAccent)
                            }
                            .padding(.horizontal, 4)
                            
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
                                VStack(spacing: 0) {
                                    let recent = Array(viewModel.transactions.prefix(10))
                                    ForEach(recent) { transaction in
                                        TransactionCard(transaction: transaction)
                                        if transaction.id != recent.last?.id {
                                            Divider()
                                                .overlay(Color.appBorder)
                                                .padding(.leading, 62)
                                        }
                                    }
                                }
                            }
                        }
                        .appCard(cornerRadius: 24, padding: 16)
                        .padding(.horizontal)
                        .padding(.top, 4)
                    }
                    .padding(.vertical)
                }
                .refreshableLoad { await viewModel.loadDashboard() }
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if viewModel.canSync {
                    Button {
                        Task { await viewModel.sync() }
                    } label: {
                        if viewModel.isSyncing {
                            ProgressView()
                                .tint(Color.appAccent)
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundColor(Color.appAccent)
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
                        .background(Color.appSurfaceElevated)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.appBorder, lineWidth: 1))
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
        // Refresh when returning from the background.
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
                                .foregroundColor(Color.appTextSecondary)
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

    /// Elapsed share of the month (days_left includes today).
    private var monthProgress: Double {
        let total = Calendar.current.range(of: .day, in: .month, for: now)?.count ?? 30
        return min(max(Double(total - daysLeft) / Double(total), 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Safe to Spend Today")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.white.opacity(0.75))

                    Text("After bills and goals".localized)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }

                Spacer()

                Text(String(format: "days_left_format".localized, daysLeft))
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
            }

            // Amount
            Text(amount.formatted)
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.4).lineLimit(1)
                .foregroundColor(.white)
                .monospacedDigit()

            // Progress bar
            VStack(spacing: 8) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.15))
                            .frame(height: 6)

                        Capsule()
                            .fill(Color.white)
                            .frame(width: geometry.size.width * monthProgress, height: 6)
                    }
                }
                .frame(height: 6)

                HStack {
                    Text("Month Progress")
                        .font(.caption)
                    Spacer()
                    Text(String(format: "percent_format".localized, Int((monthProgress * 100).rounded())))
                        .font(.caption.weight(.semibold))
                }
                .foregroundColor(.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appBurgundyCard()
    }
}

// MARK: - No Budget Prompt

struct NoBudgetPrompt: View {
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "chart.pie")
                .font(.system(size: 28))
                .foregroundColor(.appAccent)

            VStack(alignment: .leading, spacing: 4) {
                Text("No Budget Yet")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                Text("Go to the Budget tab to set up your 50/30/20 plan.")
                    .font(.caption)
                    .foregroundColor(Color.appTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 16)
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
                .font(.title3.weight(.semibold))
                .foregroundColor(.white)
            
            // 50/30/20 Progress Bars (Grayscale)
            VStack(spacing: 12) {
                BudgetCategoryRow(
                    category: .needs,
                    allocated: budget.allocatedNeeds,
                    spent: spent(.needs),
                    color: Color.needsColor
                )
                
                BudgetCategoryRow(
                    category: .wants,
                    allocated: budget.allocatedWants,
                    spent: spent(.wants),
                    color: Color.wantsColor
                )
                
                BudgetCategoryRow(
                    category: .savings,
                    allocated: budget.allocatedSavings,
                    spent: spent(.savings),
                    color: Color.savingsColor
                )
            }
        }
        .appCard()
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
                    .foregroundColor(Color.appTextSecondary)
            }
            
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.appSurfaceElevated)
                        .frame(height: 8)

                    Capsule()
                        .fill(color)
                        .frame(width: geometry.size.width * progress, height: 8)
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
            .foregroundColor(Color.appTextTertiary)
        }
    }
}

// MARK: - Transaction Card

struct TransactionCard: View {
    let transaction: Transaction

    var body: some View {
        HStack(spacing: 12) {
            TransactionIcon(transaction: transaction, size: 46)

            // Details
            VStack(alignment: .leading, spacing: 3) {
                Text(transaction.displayTitle)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .lineLimit(2)

                Text(transaction.transactionDate, style: .date)
                    .font(.caption)
                    .foregroundColor(.appTextTertiary)
            }

            Spacer()

            Text(transaction.signedDisplayAmount)
                .font(.subheadline)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundColor(transaction.type == .income ? .appSuccess : .white)
        }
        .padding(.vertical, 10)
    }
}

/// Rounded-square icon of a transaction (as in the burgundy design): income green, expense graphite.
struct TransactionIcon: View {
    let transaction: Transaction
    var size: CGFloat = 44

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(transaction.type == .income ? Color.appSuccess.opacity(0.14) : Color.appSurfaceElevated)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: transaction.source.iconName)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundColor(transaction.type == .income ? .appSuccess : .appTextSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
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
