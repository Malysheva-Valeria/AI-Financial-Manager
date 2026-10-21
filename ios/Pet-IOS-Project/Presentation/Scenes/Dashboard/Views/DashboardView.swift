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

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: "#000000")
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        if let errorMessage = viewModel.errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(.appError)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal)
                        }

                        // Safe-to-Spend Card
                        SafeToSpendCard(
                            amount: viewModel.safeToSpend,
                            daysLeft: viewModel.daysLeft,
                            fromPlan: viewModel.usesPlan
                        )
                        .padding(.horizontal)
                        
                        // Budget Overview
                        if let budget = viewModel.currentBudget {
                            BudgetOverviewCard(budget: budget)
                                .padding(.horizontal)
                        } else if !viewModel.isLoading {
                            NoBudgetPrompt()
                                .padding(.horizontal)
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
                            
                            if viewModel.transactions.isEmpty {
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
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Color(hex: "#181818"), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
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
            .overlay(alignment: .bottom) {
                if let msg = viewModel.syncMessage {
                    Text(msg)
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color(hex: "#282828"))
                        .cornerRadius(20)
                        .padding(.bottom, 24)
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
    var fromPlan: Bool = false
    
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
                        .foregroundColor(Color(hex: "#707070"))

                    if fromPlan {
                        Text("Based on your plan".localized)
                            .font(.caption)
                            .foregroundColor(Color(hex: "#A8A8A8"))
                    }
                }
                
                Spacer()
                
                Image(systemName: "banknote.fill")
                    .font(.system(size: 32))
                    .foregroundColor(Color(hex: "#D0D0D0"))
            }
            
            // Amount
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(amount.formatted)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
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
                            .frame(width: geometry.size.width * (Double(30 - daysLeft) / 30.0), height: 6)
                            .cornerRadius(3)
                    }
                }
                .frame(height: 6)
                
                HStack {
                    Text("Month Progress")
                        .font(.caption)
                    Spacer()
                    Text(String(format: "percent_format".localized, Int((Double(30 - daysLeft) / 30.0) * 100)))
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
                    spent: Money(amount: 3500, currency: "UAH"),
                    color: Color(hex: "#909090")
                )
                
                BudgetCategoryRow(
                    category: .wants,
                    allocated: budget.allocatedWants,
                    spent: Money(amount: 2100, currency: "UAH"),
                    color: Color(hex: "#B0B0B0")
                )
                
                BudgetCategoryRow(
                    category: .savings,
                    allocated: budget.allocatedSavings,
                    spent: Money(amount: 1000, currency: "UAH"),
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
        guard allocated.amount > 0 else { return 0 }
        return min(Double(truncating: spent.amount as NSDecimalNumber) / Double(truncating: allocated.amount as NSDecimalNumber), 1.0)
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
            .foregroundColor(Color(hex: "#707070"))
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
                Text(transaction.description ?? transaction.category.displayName)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                
                Text(transaction.transactionDate, style: .date)
                    .font(.caption)
                    .foregroundColor(Color(hex: "#A8A8A8"))
            }
            
            Spacer()
            
            // Amount (grayscale)
            Text((transaction.type == .income ? "+" : "-") + transaction.amount.formatted)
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
