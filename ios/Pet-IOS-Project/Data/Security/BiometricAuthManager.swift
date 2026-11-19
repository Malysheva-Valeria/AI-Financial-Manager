import Foundation
import LocalAuthentication

/// The two LAContext calls the unlock uses; LAContext conforms as is. Lets tests check which
/// policy the unlock asks for without a real Face ID prompt.
protocol DeviceOwnerAuthenticating: AnyObject {
    func canEvaluatePolicy(_ policy: LAPolicy, error: NSErrorPointer) -> Bool
    func evaluatePolicy(_ policy: LAPolicy, localizedReason: String) async throws -> Bool
}

extension LAContext: DeviceOwnerAuthenticating {}

/// Wraps LAContext to expose Face ID / Touch ID availability and prompts.
final class BiometricAuthManager {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}

    static let shared = BiometricAuthManager()

    /// Biometry with passcode fallback, so a biometry lockout can still unlock.
    static let unlockPolicy: LAPolicy = .deviceOwnerAuthentication

    /// A fresh context per prompt (an LAContext that already evaluated keeps its result).
    private let makeContext: () -> DeviceOwnerAuthenticating

    init(makeContext: @escaping () -> DeviceOwnerAuthenticating = { LAContext() }) {
        self.makeContext = makeContext
    }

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

    /// Face ID / Touch ID with passcode fallback.
    /// - Returns: `true` on success, `false` on failure or cancellation.
    @discardableResult
    func authenticate(reason: String) async -> Bool {
        let context = makeContext()
        var error: NSError?

        guard context.canEvaluatePolicy(Self.unlockPolicy, error: &error) else {
            return false
        }

        // Cancel, failure and lockout all throw: none of them unlocks.
        return (try? await context.evaluatePolicy(Self.unlockPolicy, localizedReason: reason)) ?? false
    }
}
