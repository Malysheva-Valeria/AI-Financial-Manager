import Foundation
import Security

/// Helper class to manage secure storage of data such as JWT tokens in the iOS Keychain.
final class KeychainManager {

    static let shared = KeychainManager()

    // Key used to identify the JWT token in the Keychain
    private let tokenKey = "com.financeapp.jwtToken"
    
    // Identifier for the App Group to share Keychain items with Widgets
    // Make sure this matches the App Group defined in your Target Capabilities!
    private let accessGroup = "group.com.financeapp.shared"

    private init() {}

    /// Saves the provided JWT token securely to the Keychain.
    /// - Parameter token: The JWT token string.
    func saveToken(_ token: String) {
        guard let tokenData = token.data(using: .utf8) else {
            print("KeychainManager: Failed to convert token to Data.")
            return
        }

        // Create the base query for adding the item
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tokenKey,
            
            // Allow access from Widget and Main App using App Group
            kSecAttrAccessGroup as String: accessGroup,
            
            // Require the device to be unlocked to reading this token
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            
            // Do NOT sync JWT token to other iCloud devices for security reasons
            kSecAttrSynchronizable as String: kCFBooleanFalse!,
            
            kSecValueData as String: tokenData
        ]

        // First attempt to add the item
        let status = SecItemAdd(query as CFDictionary, nil)

        // If the item already exists, we must update it instead
        if status == errSecDuplicateItem {
            // Remove the attributes that shouldn't be in the update query
            let updateQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: tokenKey,
                kSecAttrAccessGroup as String: accessGroup,
                kSecAttrSynchronizable as String: kCFBooleanFalse!
            ]

            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: tokenData,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            ]

            let updateStatus = SecItemUpdate(updateQuery as CFDictionary, attributesToUpdate as CFDictionary)
            if updateStatus != errSecSuccess {
                print("KeychainManager: Failed to update token. Status code: \(updateStatus)")
            } else {
                print("KeychainManager: Token updated successfully.")
            }
        } else if status != errSecSuccess {
            print("KeychainManager: Failed to save token. Status code: \(status)")
        } else {
            print("KeychainManager: Token saved successfully.")
        }
    }

    /// Loads the JWT token from the Keychain.
    /// - Returns: The stored token as a String, or nil if none exists or an error occurs.
    func loadToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tokenKey,
            kSecAttrAccessGroup as String: accessGroup,
            kSecAttrSynchronizable as String: kCFBooleanFalse!,
            
            // Request the actual data
            kSecReturnData as String: kCFBooleanTrue!,
            
            // We only expect one match
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var dataTypeRef: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &dataTypeRef)

        if status == errSecSuccess, let data = dataTypeRef as? Data, let token = String(data: data, encoding: .utf8) {
            return token
        } else if status != errSecItemNotFound {
            print("KeychainManager: Failed to load token. Status code: \(status)")
        }
        
        return nil
    }

    /// Deletes the JWT token from the Keychain.
    func deleteToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tokenKey,
            kSecAttrAccessGroup as String: accessGroup,
            kSecAttrSynchronizable as String: kCFBooleanFalse!
        ]

        let status = SecItemDelete(query as CFDictionary)
        
        if status != errSecSuccess && status != errSecItemNotFound {
            print("KeychainManager: Failed to delete token. Status code: \(status)")
        } else {
            print("KeychainManager: Token deleted successfully or did not exist.")
        }
    }
}
