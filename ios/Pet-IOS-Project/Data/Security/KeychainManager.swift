import Foundation
import Security

/// Helper class to manage secure storage of data such as JWT tokens in the iOS Keychain.
final class KeychainManager {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}

    static let shared = KeychainManager()

    // Keychain key for the access token
    private let tokenKey = "com.financeapp.jwtToken"

    // Keychain key for the refresh token
    private let refreshTokenKey = "com.financeapp.refreshToken"

    // No access group: the app has no keychain-access-groups entitlement.

    private init() {}

    // MARK: - Access Token

    /// Saves the provided JWT access token securely to the Keychain.
    func saveToken(_ token: String) {
        save(token, forAccount: tokenKey)
    }

    /// Loads the JWT access token from the Keychain.
    /// - Returns: The stored token as a String, or nil if none exists or an error occurs.
    func loadToken() -> String? {
        load(forAccount: tokenKey)
    }

    /// Deletes the JWT access token from the Keychain.
    func deleteToken() {
        delete(forAccount: tokenKey)
    }

    // MARK: - Refresh Token

    /// Saves the provided JWT refresh token securely to the Keychain.
    func saveRefreshToken(_ token: String) {
        save(token, forAccount: refreshTokenKey)
    }

    /// Loads the JWT refresh token from the Keychain.
    func loadRefreshToken() -> String? {
        load(forAccount: refreshTokenKey)
    }

    /// Deletes the JWT refresh token from the Keychain.
    func deleteRefreshToken() {
        delete(forAccount: refreshTokenKey)
    }

    // MARK: - Generic Keychain Operations

    private func save(_ value: String, forAccount account: String) {
        guard let valueData = value.data(using: .utf8) else {
            #if DEBUG
            print("KeychainManager: Failed to convert value to Data for account \(account).")
            #endif
            return
        }

        // Create the base query for adding the item
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,

            // Require the device to be unlocked to reading this value
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,

            // Do NOT sync to other iCloud devices for security reasons
            kSecAttrSynchronizable as String: kCFBooleanFalse!,

            kSecValueData as String: valueData
        ]

        // First attempt to add the item
        let status = SecItemAdd(query as CFDictionary, nil)

        // If the item already exists, we must update it instead
        if status == errSecDuplicateItem {
            let updateQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: account,
                    kSecAttrSynchronizable as String: kCFBooleanFalse!
            ]

            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: valueData,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            ]

            let updateStatus = SecItemUpdate(updateQuery as CFDictionary, attributesToUpdate as CFDictionary)
            if updateStatus != errSecSuccess {
                #if DEBUG
                print("KeychainManager: Failed to update \(account). Status code: \(updateStatus)")
                #endif
            }
        } else if status != errSecSuccess {
            #if DEBUG
            print("KeychainManager: Failed to save \(account). Status code: \(status)")
            #endif
        }
    }

    private func load(forAccount account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse!,

            // Request the actual data
            kSecReturnData as String: kCFBooleanTrue!,

            // We only expect one match
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var dataTypeRef: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &dataTypeRef)

        if status == errSecSuccess, let data = dataTypeRef as? Data, let value = String(data: data, encoding: .utf8) {
            return value
        } else if status != errSecItemNotFound {
            #if DEBUG
            print("KeychainManager: Failed to load \(account). Status code: \(status)")
            #endif
        }

        return nil
    }

    private func delete(forAccount account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse!
        ]

        let status = SecItemDelete(query as CFDictionary)

        if status != errSecSuccess && status != errSecItemNotFound {
            #if DEBUG
            print("KeychainManager: Failed to delete \(account). Status code: \(status)")
            #endif
        }
    }
}

// MARK: - Fresh install

/// Keychain survives app deletion; the first launch after install starts signed out.
enum FreshInstallGuard {
    static let launchedKey = "com.financeapp.hasLaunchedBefore"

    /// - Returns: `true` if this was the first launch and `wipe` ran.
    @discardableResult
    static func wipeLeftoverSessionIfNeeded(
        defaults: UserDefaults = .standard,
        wipe: () -> Void = {
            KeychainManager.shared.deleteToken()
            KeychainManager.shared.deleteRefreshToken()
        }
    ) -> Bool {
        guard !defaults.bool(forKey: launchedKey) else { return false }
        wipe()
        defaults.set(true, forKey: launchedKey)
        return true
    }
}
