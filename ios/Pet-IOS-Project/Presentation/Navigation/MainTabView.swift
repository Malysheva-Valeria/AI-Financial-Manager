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
    /// The custom bar sits in a ZStack, so it rode up on top of the keyboard and covered the
    /// chat input and form fields; it is hidden while the on-screen keyboard is up.
    @State private var keyboardVisible = false
    /// Height of the custom bar above the bottom safe area (measured; 64 until the first layout).
    @State private var barHeight: CGFloat = 64

    /// The floating "+" sticks out 32pt above the bar on every tab but the Advisor.
    private func reservedBarHeight(withAddButton: Bool = true) -> CGFloat {
        keyboardVisible ? 0 : barHeight + (withAddButton ? 24 : 0)
    }
    
    var body: some View {
        // The system tab bar is hidden (on iOS 26 its glass capsule showed above the custom bar on
        // smaller iPhones). Each tab reserves the custom bar's measured height at the bottom, so
        // the end of every list stays reachable above the bar.
        ZStack(alignment: .bottom) {
        TabView(selection: $selectedTab) {
            DashboardView()
                .modifier(CustomTabBarSpace(height: reservedBarHeight()))
                .tag(0)

            BudgetView()
                .modifier(CustomTabBarSpace(height: reservedBarHeight()))
                .tag(1)

            AdvisorView()
                .modifier(CustomTabBarSpace(height: reservedBarHeight(withAddButton: false)))
                .tag(2)

            SettingsView()
                .modifier(CustomTabBarSpace(height: reservedBarHeight()))
                .tag(3)
        }
        .tint(.appAccent)
            // Custom Tab Bar
            if !keyboardVisible {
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
            .padding(.horizontal, 16)   // 32 truncated "Налаштування" on a 375pt-wide iPhone SE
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
            .overlay(alignment: .top) {
                // Floating Add Button. Hidden on the Advisor tab: it floats 32pt above the bar
                // and covered the chat input pinned to the bottom of that screen.
                if selectedTab != 2 {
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
                    .offset(y: -32)
                    .accessibilityLabel("Add transaction".localized)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: selectedTab)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            // With a hardware keyboard iOS still reports a tall frame, but placed below the
            // screen (only a short strip shows): count only the part that is on screen.
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
            let screenHeight = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?
                .screen.bounds.height ?? frame.maxY
            keyboardVisible = screenHeight - frame.minY > 100
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .sheet(isPresented: $showingAddTransaction) {
            AddTransactionView()
        }
        .task {
            await PushRegistrationService.shared.requestAuthorizationAndRegister()
            await PushRegistrationService.shared.syncLanguageIfNeeded()
            // After login / app start: restore the local cash reminder from the server value.
            await CashReminderService.shared.syncFromServer()
        }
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
                
                Text(title.localized)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(isSelected ? .appAccent : .appTextSecondary)
        }
        // Like the system tab bar: text stops growing at xxLarge (labels broke into "Бю-джет"),
        // and a long press shows the large-content viewer for bigger accessibility sizes.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityShowsLargeContentViewer()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    MainTabView()
}

/// Hides the system tab bar and keeps the tab's content clear of the custom one.
private struct CustomTabBarSpace: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .tabBar)
            // A safe-area inset set out here does not reach into the tab's NavigationStack.
            // Scroll views get a content margin (an environment value); views pinned to the
            // bottom (the chat input, the sync toast) read `customTabBarInset` themselves.
            .contentMargins(.bottom, height, for: .scrollContent)
            .environment(\.customTabBarInset, height)
    }
}

extension EnvironmentValues {
    /// Height of the custom tab bar (and the "+" above it) that covers the bottom of each tab.
    @Entry var customTabBarInset: CGFloat = 0
}
