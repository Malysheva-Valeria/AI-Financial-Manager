// Secure token storage abstraction.

import Foundation

protocol StorageServiceProtocol {
    func saveToken(_ token: String)
    func loadToken() -> String?
    func deleteToken()

    func saveRefreshToken(_ token: String)
    func loadRefreshToken() -> String?
    func deleteRefreshToken()
}

extension KeychainManager: StorageServiceProtocol {}
