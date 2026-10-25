//
//  BiometricAuthManager.swift
//  Pet-IOS-Project
//

import Foundation
import LocalAuthentication

/// Wraps LAContext to expose Face ID / Touch ID availability and prompts.
final class BiometricAuthManager {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}

    static let shared = BiometricAuthManager()

    private init() {}

    enum BiometryKind {
        case none
        case touchID
        case faceID

        var displayName: String {
            switch self {
            case .none: return "Biometric Authentication".localized
            case .touchID: return "Touch ID"
            case .faceID: return "Face ID"
            }
        }
    }

    /// The kind of biometry available on this device, without prompting the user.
    var availableBiometry: BiometryKind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        default: return .none
        }
    }

    var canUseBiometrics: Bool {
        availableBiometry != .none
    }

    /// Prompts the user for Face ID / Touch ID.
    /// - Returns: `true` if authentication succeeded, `false` on any failure or cancellation.
    @discardableResult
    func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }

        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: reason
            ) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}
