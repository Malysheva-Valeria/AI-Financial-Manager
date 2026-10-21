//
//  AppCoordinator.swift
//  Pet-IOS-Project
//
//  Centralized app state machine.
//  Views observe `state` and render the correct root view.
//

import Foundation
import Combine
import SwiftUI

enum AppState {
    case loading          // Checking Keychain on launch
    case notAuthenticated // No valid token — show Login/Register
    case onboarding       // Just registered — choose tracking mode
    case locked           // Valid token, but biometric lock is enabled and unverified
    case authenticated    // Token present (and unlocked, if applicable) — show main app
}

@MainActor
final class AppCoordinator: ObservableObject {
    @Published var state: AppState = .loading

    // Called once on app launch to resolve initial state
    func checkAuthStatus() {
        guard let token = KeychainManager.shared.loadToken(), !token.isEmpty else {
            state = .notAuthenticated
            return
        }
        APIClient.shared.setAccessToken(token)
        state = BiometricLockSettings.isEnabled && BiometricAuthManager.shared.canUseBiometrics
            ? .locked
            : .authenticated
    }

    /// Prompts Face ID / Touch ID; advances to `.authenticated` on success.
    func unlockWithBiometrics() async {
        let reason = "Unlock \(AppConfig.appName) to access your finances"
        if await BiometricAuthManager.shared.authenticate(reason: reason) {
            state = .authenticated
        }
    }

    func didLogin() {
        state = .authenticated
    }

    func didRegister() {
        state = .onboarding
    }

    func didCompleteOnboarding() {
        state = .authenticated
    }

    func didLogout() {
        KeychainManager.shared.deleteToken()
        KeychainManager.shared.deleteRefreshToken()
        APIClient.shared.clearAccessToken()
        WidgetSnapshotStore.clear()
        state = .notAuthenticated
    }
}
