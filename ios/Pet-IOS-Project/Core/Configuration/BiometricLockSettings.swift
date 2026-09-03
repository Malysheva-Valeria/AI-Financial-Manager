//
//  BiometricLockSettings.swift
//  Pet-IOS-Project
//

import Foundation

/// Persists whether the user has opted in to requiring Face ID / Touch ID on launch.
enum BiometricLockSettings {
    private static let key = "com.financeapp.biometricLockEnabled"

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
