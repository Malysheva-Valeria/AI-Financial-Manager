//
//  MainTabView.swift
//  Pet-IOS-Project
//
//  Main App Navigation with TabView
//

import SwiftUI

struct MainTabView: View {
    @State private var selectedTab = 0
    @State private var showingAddTransaction = false
    
    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                // Dashboard
                DashboardView()
                    .tag(0)

                // Budget
                BudgetView()
                    .tag(1)

                // AI Advisor
                AdvisorView()
                    .tag(2)

                // Settings
                SettingsView()
                    .tag(3)
            }
            .tint(.appAccent)
            
            // Custom Tab Bar
            HStack(spacing: 0) {
                TabBarButton(
                    icon: "chart.bar.fill",
                    title: "Dashboard",
                    isSelected: selectedTab == 0,
                    action: { selectedTab = 0 }
                )

                Spacer()

                TabBarButton(
                    icon: "chart.pie.fill",
                    title: "Budget",
                    isSelected: selectedTab == 1,
                    action: { selectedTab = 1 }
                )

                Spacer()

                // Center spacer for floating add button
                Spacer()
                    .frame(width: 56)

                Spacer()

                TabBarButton(
                    icon: "message.fill",
                    title: "Advisor",
                    isSelected: selectedTab == 2,
                    action: { selectedTab = 2 }
                )

                Spacer()

                TabBarButton(
                    icon: "gearshape.fill",
                    title: "Settings",
                    isSelected: selectedTab == 3,
                    action: { selectedTab = 3 }
                )
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 12)
            .background(
                Color.appSurface
                    .ignoresSafeArea(edges: .bottom)
            )
            .overlay(
                Rectangle()
                    .fill(Color.appBorder)
                    .frame(height: 1),
                    alignment: .top
            )
            .overlay(
                // Floating Add Button
                Button(action: {
                    showingAddTransaction = true
                }) {
                    Image(systemName: "plus")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundColor(.appBackground)
                    .frame(width: 56, height: 56)
                    .background(Color.appAccent)
                    .clipShape(Circle())
                    .shadow(color: Color.appAccent.opacity(0.3), radius: 10, x: 0, y: 5)
                }
                .offset(y: -32),
                alignment: .top
            )
        }
        .sheet(isPresented: $showingAddTransaction) {
            AddTransactionView()
        }
        .task { await PushRegistrationService.shared.requestAuthorizationAndRegister() }
    }
}

// MARK: - Tab Bar Button

struct TabBarButton: View {
    let icon: String
    let title: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                
                Text(title)
                    .font(.caption2)
            }
            .foregroundColor(isSelected ? .appAccent : .appTextSecondary)
        }
    }
}

#Preview {
    MainTabView()
}
