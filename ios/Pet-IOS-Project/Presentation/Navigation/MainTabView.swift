// Main tab navigation.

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
        // Custom tab bar; each tab reserves its height at the bottom.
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
            .padding(.horizontal, 8)   // fits "Налаштування" on a 375pt screen
            .padding(.vertical, 8)
            .background(
                // Floating dark capsule over a fade, as in the burgundy design.
                Capsule(style: .continuous)
                    .fill(Color.appSurface.opacity(0.92))
                    .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 16, x: 0, y: 8)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .background(
                LinearGradient(colors: [Color.appBackground.opacity(0), Color.appBackground],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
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
                        .foregroundColor(.appOnAccent)
                        .frame(width: 56, height: 56)
                        .background(
                            Circle().fill(
                                LinearGradient(colors: [Color(hex: "#E8566F"), Color.appAccent],
                                               startPoint: .top, endPoint: .bottom)
                            )
                        )
                        .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
                        .shadow(color: Color.appAccent.opacity(0.5), radius: 14, x: 0, y: 6)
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
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: isSelected ? .semibold : .regular))

                Text(title.localized)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(isSelected ? .appAccent : .appTextSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? Color.appSurfaceElevated : Color.clear)
            )
        }
        // Cap text size like the system tab bar; long press shows large content.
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
            // Scroll views get a bottom content margin; pinned views read customTabBarInset.
            .contentMargins(.bottom, height, for: .scrollContent)
            .environment(\.customTabBarInset, height)
    }
}

extension EnvironmentValues {
    /// Height of the custom tab bar (and the "+" above it) that covers the bottom of each tab.
    @Entry var customTabBarInset: CGFloat = 0
}
