// App entry point.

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
        // Expected when the signing team/App ID lacks the Push Notifications capability (and in a
        // simulator without an Apple ID); the app works fine without pushes.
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
        // Before anything reads the Keychain (APIClient.shared, AppCoordinator).
        FreshInstallGuard.wipeLeftoverSessionIfNeeded()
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
            if let configurationError = APIConfig.configurationError {
                // Release build without a valid API_BASE_URL.
                ConfigurationErrorView(message: configurationError)
            } else {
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
        }
        // The app switcher snapshot is taken as the scene leaves .active: cover balances and
        // transactions so they are not readable there (even with the Face ID lock on).
        .overlay {
            if scenePhase != .active && coordinator.state == .authenticated {
                PrivacyCoverView()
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
            // After appDidBecomeActive: when it re-locks, the shield goes away over LockedView.
            if phase != .active && coordinator.state == .authenticated {
                PrivacyShield.show()
            } else {
                PrivacyShield.hide()
            }
        }
    }
}

// MARK: - Privacy shield window (app switcher, above sheets)

/// Window above everything that hides content in the app switcher.
enum PrivacyShield {
    private static var window: UIWindow?

    static func show() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState != .unattached })
        else { return }
        let shield = UIWindow(windowScene: scene)
        shield.windowLevel = .alert + 1
        shield.overrideUserInterfaceStyle = .dark
        shield.rootViewController = UIHostingController(rootView: PrivacyCoverView())
        shield.isHidden = false
        window = shield
    }

    static func hide() {
        window?.isHidden = true
        window = nil
    }
}

// MARK: - Build configuration error (Release without API_BASE_URL)

/// Developer-facing: only a misconfigured Release build can show it, so it is not localized.
struct ConfigurationErrorView: View {
    let message: String

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 48))
                    .foregroundColor(.appError)
                Text(verbatim: "This build is not configured")
                    .font(.headline)
                    .foregroundColor(.appTextPrimary)
                Text(verbatim: "\(message). Set API_BASE_URL in Configuration/Production.xcconfig and rebuild.")
                    .font(.subheadline)
                    .foregroundColor(.appTextSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
    }
}

// MARK: - Privacy cover (app switcher)

struct PrivacyCoverView: View {
    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            Image(systemName: "lock.fill")
                .font(.system(size: 48))
                .foregroundColor(.appAccent)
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
                    case .forgotPassword(let email):
                        ForgotPasswordView(email: email)
                    }
                }
        }
        .environmentObject(router)
    }
}
