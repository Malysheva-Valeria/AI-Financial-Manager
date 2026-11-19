import Foundation
import Combine

@MainActor
class OnboardingViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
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
            error = "Please enter your Monobank token".localized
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
            // Trim whitespace from a pasted token.
            let token = monobankToken.trimmingCharacters(in: .whitespacesAndNewlines)
            try await userRepository.updateSettings(
                trackingMode: selectedMode,
                monobankToken: selectedMode == .autoMono ? token : nil
            )
            monobankToken = ""          // not kept in memory once the server has it
            isComplete = true
        } catch {
            self.error = error.monobankUserMessage
        }

        isLoading = false
    }
}
