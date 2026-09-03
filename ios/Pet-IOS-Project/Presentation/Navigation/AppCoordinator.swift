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
    case authenticated    // Token present — show main app
}

@MainActor
final class AppCoordinator: ObservableObject {
    @Published var state: AppState = .loading

    // Called once on app launch to resolve initial state
    func checkAuthStatus() {
        if let token = KeychainManager.shared.loadToken(), !token.isEmpty {
            APIClient.shared.setAccessToken(token)
            state = .authenticated
        } else {
            state = .notAuthenticated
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
        APIClient.shared.clearAccessToken()
        state = .notAuthenticated
    }
}
