//
//  LoginViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class LoginViewModel: ObservableObject {
    @Published var email: String = ""
    @Published var password: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var isLoggedIn: Bool = false

    private let authService: AuthServiceProtocol

    init() {
        self.authService = AuthEndpoint()
    }

    init(authService: AuthServiceProtocol) {
        self.authService = authService
    }

    var isFormValid: Bool {
        !email.isEmpty && email.contains("@") && password.count >= 6
    }

    func login() async {
        guard isFormValid else {
            errorMessage = "Please enter a valid email and password"
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            let response = try await authService.login(email: email, password: password)
            KeychainManager.shared.saveToken(response.accessToken)
            if let refreshToken = response.refreshToken {
                KeychainManager.shared.saveRefreshToken(refreshToken)
            }
            APIClient.shared.setAccessToken(response.accessToken)
            isLoggedIn = true
        } catch let error as NetworkError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "Login failed. Please try again."
        }

        isLoading = false
    }

    func clearError() {
        errorMessage = nil
    }
}
