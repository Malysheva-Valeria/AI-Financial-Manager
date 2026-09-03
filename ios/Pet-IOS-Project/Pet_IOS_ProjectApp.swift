//
//  Pet_IOS_ProjectApp.swift
//  Pet-IOS-Project
//
//  App entry point — drives navigation via AppCoordinator.
//

import SwiftUI

@main
struct Pet_IOS_ProjectApp: App {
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
