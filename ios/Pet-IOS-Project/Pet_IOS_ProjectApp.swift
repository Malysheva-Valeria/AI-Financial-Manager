//
//  Pet_IOS_ProjectApp.swift
//  Pet-IOS-Project
//
//  App entry point — drives navigation via AppCoordinator.
//

import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await PushRegistrationService.shared.didRegister(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Expected until the Push Notifications capability is enabled (and always in the simulator
        // without an Apple ID); the app works fine without pushes.
        #if DEBUG
        print("Push registration unavailable: \(error.localizedDescription)")
        #endif
    }
}

@main
struct Pet_IOS_ProjectApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var coordinator = AppCoordinator()

    init() {
        AppAssembly.shared.registerServices()
        Self.styleSegmentedControls()
    }

    /// The default segmented control on our black background left unselected segments almost
    /// invisible (dark grey on black). Readable text on both states, app-wide.
    private static func styleSegmentedControls() {
        let control = UISegmentedControl.appearance()
        control.backgroundColor = UIColor(white: 0.12, alpha: 1)
        control.selectedSegmentTintColor = UIColor(white: 0.85, alpha: 1)
        control.setTitleTextAttributes([.foregroundColor: UIColor(white: 0.75, alpha: 1)], for: .normal)
        control.setTitleTextAttributes([.foregroundColor: UIColor.black], for: .selected)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(coordinator)
                // The UI is designed dark-only; system sheets, alerts and Forms must match.
                .preferredColorScheme(.dark)
                // Dragging any form or list puts the keyboard away (the tab bar hides under it).
                .scrollDismissesKeyboard(.interactively)
        }
    }
}

// MARK: - Root View

struct RootView: View {
    @EnvironmentObject var coordinator: AppCoordinator
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch coordinator.state {
            case .loading:
                ZStack {
                    Color.appBackground.ignoresSafeArea()
                    ProgressView()
                        .tint(.appAccent)
                        .scaleEffect(1.5)
                }

            case .notAuthenticated:
                AuthFlowView()

            case .onboarding:
                OnboardingView()

            case .locked:
                LockedView()

            case .authenticated:
                MainTabView()
            }
        }
        .onAppear {
            coordinator.checkAuthStatus()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: coordinator.appDidEnterBackground()
            case .active: coordinator.appDidBecomeActive()
            default: break
            }
        }
    }
}

// MARK: - Auth Flow Container

struct AuthFlowView: View {
    @StateObject private var router = NavigationRouter()

    var body: some View {
        NavigationStack(path: $router.authPath) {
            LoginView()
                .navigationDestination(for: AuthRoute.self) { route in
                    switch route {
                    case .register:
                        RegisterView()
                    }
                }
        }
        .environmentObject(router)
    }
}
