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
        // No working backend logout route exists yet — clear local state only.
        storage.deleteToken()
        storage.deleteRefreshToken()
        APIClient.shared.clearAccessToken()
        WidgetSnapshotStore.clear()
    }
}
