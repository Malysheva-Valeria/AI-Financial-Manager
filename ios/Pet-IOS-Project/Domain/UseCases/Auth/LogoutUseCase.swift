//
//  LogoutUseCase.swift
//  Pet-IOS-Project
//

import Foundation

class LogoutUseCase {
    func execute() async throws {
        // No working backend logout route exists yet — clear local state only.
        KeychainManager.shared.deleteToken()
        KeychainManager.shared.deleteRefreshToken()
        APIClient.shared.clearAccessToken()
    }
}
