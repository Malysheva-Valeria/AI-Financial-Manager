//
//  Pet_IOS_ProjectApp.swift
//  Pet-IOS-Project
//
//  App entry point — drives navigation via AppCoordinator.
//

import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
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
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(coordinator)
        }
    }
}

// MARK: - Root View

struct RootView: View {
    @EnvironmentObject var coordinator: AppCoordinator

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
