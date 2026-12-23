import Foundation
import Combine

/// Two steps: request a code by email, then enter it with a new password.
@MainActor
class ForgotPasswordViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}

    enum Step { case email, code }

    @Published var step: Step = .email
    @Published var email: String
    @Published var code: String = ""
    @Published var newPassword: String = ""
    @Published var confirmPassword: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var infoMessage: String?
    @Published var isLoggedIn: Bool = false

    private let service: PasswordResetServiceProtocol
    private let storage: StorageServiceProtocol

    init(email: String = "") {
        self.email = email
        self.service = AuthEndpoint()
        self.storage = KeychainManager.shared
    }

    init(email: String = "", service: PasswordResetServiceProtocol, storage: StorageServiceProtocol) {
        self.email = email
        self.service = service
        self.storage = storage
    }

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canSendCode: Bool {
        trimmedEmail.contains("@") && !isLoading
    }

    var passwordError: String? {
        guard !newPassword.isEmpty else { return nil }
        if newPassword.count < 8 { return "At least 8 characters required".localized }
        if !newPassword.contains(where: \.isUppercase) { return "Must include an uppercase letter".localized }
        if !newPassword.contains(where: \.isNumber) { return "Must include a digit".localized }
        if !confirmPassword.isEmpty && newPassword != confirmPassword { return "Passwords don't match".localized }
        return nil
    }

    var canReset: Bool {
        code.count == 6 && code.allSatisfy(\.isNumber) && !newPassword.isEmpty
            && newPassword == confirmPassword && passwordError == nil && !isLoading
    }

    func sendCode() async {
        guard canSendCode else { return }
        isLoading = true
        errorMessage = nil
        do {
            try await service.requestPasswordReset(email: trimmedEmail)
            infoMessage = "If an account with this email exists, we sent a 6-digit code to it.".localized
            step = .code
        } catch let error as NetworkError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "Something went wrong. Please try again.".localized
        }
        isLoading = false
    }

    func resetPassword() async {
        guard canReset else { return }
        isLoading = true
        errorMessage = nil
        do {
            let response = try await service.resetPassword(email: trimmedEmail, code: code, newPassword: newPassword)
            storage.saveToken(response.accessToken)
            if let refreshToken = response.refreshToken {
                storage.saveRefreshToken(refreshToken)
            }
            APIClient.shared.setAccessToken(response.accessToken)
            isLoggedIn = true
        } catch NetworkError.httpError(400, _) {
            errorMessage = "Invalid or expired code".localized
        } catch let error as NetworkError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "Something went wrong. Please try again.".localized
        }
        isLoading = false
    }

    /// Back to the email step to get a new code.
    func startOver() {
        step = .email
        code = ""
        errorMessage = nil
        infoMessage = nil
    }
}
