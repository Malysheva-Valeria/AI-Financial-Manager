import Foundation
import Combine

@MainActor
class LoginViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var email: String = ""
    @Published var password: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var isLoggedIn: Bool = false

    private let authService: AuthServiceProtocol
    private let storage: StorageServiceProtocol

    init() {
        self.authService = AuthEndpoint()
        self.storage = KeychainManager.shared
    }

    init(authService: AuthServiceProtocol, storage: StorageServiceProtocol) {
        self.authService = authService
        self.storage = storage
    }

    /// Autofill/keyboard suggestions often add a trailing space; the API would not match it.
    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isFormValid: Bool {
        !trimmedEmail.isEmpty && trimmedEmail.contains("@") && password.count >= 6
    }

    func login() async {
        guard isFormValid else {
            errorMessage = "Please enter a valid email and password".localized
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            let response = try await authService.login(email: trimmedEmail, password: password)
            storage.saveToken(response.accessToken)
            if let refreshToken = response.refreshToken {
                storage.saveRefreshToken(refreshToken)
            }
            APIClient.shared.setAccessToken(response.accessToken)
            isLoggedIn = true
        } catch NetworkError.unauthorized {
            // On the login screen a 401 means wrong credentials, not an expired session.
            errorMessage = "Invalid email or password".localized
        } catch let error as NetworkError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "Login failed. Please try again.".localized
        }

        isLoading = false
    }

    func clearError() {
        errorMessage = nil
    }
}
