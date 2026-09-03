//
//  OnboardingViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class OnboardingViewModel: ObservableObject {
    @Published var selectedMode: TrackingMode = .manual
    @Published var monobankToken: String = ""
    @Published var isLoading: Bool = false
    @Published var error: String?
    @Published var currentStep: OnboardingStep = .modeSelection
    @Published var isComplete: Bool = false

    private let userRepository: UserRepositoryProtocol

    init() {
        self.userRepository = UserRepository()
    }

    init(userRepository: UserRepositoryProtocol) {
        self.userRepository = userRepository
    }

    // Called from ModeSelectionView "Continue" button
    func confirmMode() async {
        if selectedMode == .autoMono {
            currentStep = .monobankSetup
        } else {
            await saveSettings()
        }
    }

    // Called from MonobankSetupView "Connect" button
    func saveMonobankToken() async {
        guard !monobankToken.trimmingCharacters(in: .whitespaces).isEmpty else {
            error = "Please enter your Monobank token"
            return
        }
        await saveSettings()
    }

    // Called from MonobankSetupView "Skip" button
    func skipMonobankSetup() async {
        selectedMode = .manual
        monobankToken = ""
        await saveSettings()
    }

    private func saveSettings() async {
        isLoading = true
        error = nil

        do {
            try await userRepository.updateSettings(
                trackingMode: selectedMode,
                monobankToken: selectedMode == .autoMono ? monobankToken : nil
            )
            isComplete = true
        } catch let e as NetworkError {
            error = e.localizedDescription
        } catch {
            self.error = "Failed to save settings. Please try again."
        }

        isLoading = false
    }
}
