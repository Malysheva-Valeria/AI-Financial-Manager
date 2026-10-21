//
//  LogoutUseCase.swift
//  Pet-IOS-Project
//

import Foundation

class LogoutUseCase {
    private let storage: StorageServiceProtocol

    init() {
        self.storage = KeychainManager.shared
    }

    init(storage: StorageServiceProtocol) {
        self.storage = storage
    }

    func execute() async throws {
        // Stop pushes to this device while we still hold a valid access token.
        await PushRegistrationService.shared.unregister()
        // No working backend logout route exists yet — clear local state only.
        storage.deleteToken()
        storage.deleteRefreshToken()
        APIClient.shared.clearAccessToken()
        WidgetSnapshotStore.clear()
    }
}
