//
//  RegisterViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class RegisterViewModel: ObservableObject {
    @Published var email: String = ""
    @Published var password: String = ""
    @Published var confirmPassword: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var isRegistered: Bool = false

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

    var isFormValid: Bool {
        !email.isEmpty &&
        email.contains("@") &&
        password.count >= 8 &&
        password == confirmPassword &&
        password.contains(where: \.isUppercase) &&
        password.contains(where: \.isNumber)
    }

    var passwordError: String? {
        guard !password.isEmpty && !confirmPassword.isEmpty else { return nil }
        if password != confirmPassword { return "Passwords don't match" }
        if password.count < 8 { return "At least 8 characters required" }
        if !password.contains(where: \.isUppercase) { return "Must include an uppercase letter" }
        if !password.contains(where: \.isNumber) { return "Must include a digit" }
        return nil
    }

    func register() async {
        guard isFormValid else {
            errorMessage = "Please fill all required fields correctly"
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            let response = try await authService.register(email: email, password: password)
            storage.saveToken(response.accessToken)
            if let refreshToken = response.refreshToken {
                storage.saveRefreshToken(refreshToken)
            }
            APIClient.shared.setAccessToken(response.accessToken)
            isRegistered = true
        } catch let error as NetworkError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "Registration failed. Please try again."
        }

        isLoading = false
    }

    func clearError() {
        errorMessage = nil
    }
}
