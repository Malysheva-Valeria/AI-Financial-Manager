//
//  SettingsViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class SettingsViewModel: ObservableObject {
    @Published var trackingMode: TrackingMode = .manual
    @Published var monobankToken: String = ""
    @Published var cashReminder: Bool = true
    @Published var isLoading: Bool = false
    @Published var isLoggedOut: Bool = false
    @Published var userEmail: String = ""
    @Published var saveError: String?
    @Published var deleteError: String?
    @Published var isDeletingAccount: Bool = false
    @Published var biometricLockEnabled: Bool = BiometricLockSettings.isEnabled {
        didSet { BiometricLockSettings.isEnabled = biometricLockEnabled }
    }

    let canUseBiometrics = BiometricAuthManager.shared.canUseBiometrics
    var biometryName: String { BiometricAuthManager.shared.availableBiometry.displayName }

    private let logoutUseCase: LogoutUseCase
    private let userRepository: UserRepositoryProtocol

    init() {
        self.logoutUseCase = LogoutUseCase()
        self.userRepository = UserRepository()
    }

    init(logoutUseCase: LogoutUseCase, userRepository: UserRepositoryProtocol) {
        self.logoutUseCase = logoutUseCase
        self.userRepository = userRepository
    }

    func loadProfile() async {
        do {
            let profile = try await userRepository.getCurrentUser()
            userEmail = profile.email
            trackingMode = profile.trackingMode
        } catch {
            // Non-critical; keep defaults
        }
    }

    func saveSettings() {
        Task {
            isLoading = true
            saveError = nil
            do {
                try await userRepository.updateSettings(
                    trackingMode: trackingMode,
                    monobankToken: trackingMode == .autoMono ? monobankToken : nil
                )
            } catch let error as NetworkError {
                saveError = error.localizedDescription
            } catch {
                saveError = "Failed to save. Please try again."
            }
            isLoading = false
        }
    }

    func logout() async {
        isLoading = true
        do {
            try await logoutUseCase.execute()
        } catch {
            // Always signal logout even on error
        }
        isLoggedOut = true
        isLoading = false
    }

    func deleteAccount() async {
        isDeletingAccount = true
        deleteError = nil
        do {
            try await userRepository.deleteAccount()
            try? await logoutUseCase.execute()
            isLoggedOut = true
        } catch let error as NetworkError {
            deleteError = error.localizedDescription
        } catch {
            deleteError = "Failed to delete account. Please try again."
        }
        isDeletingAccount = false
    }
}
