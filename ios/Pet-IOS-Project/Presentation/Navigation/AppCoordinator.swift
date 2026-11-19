// App state machine; views render the root for `state`.

import Foundation
import Combine
import SwiftUI

enum AppState {
    case loading          // Checking Keychain on launch
    case notAuthenticated // No valid token — show Login/Register
    case onboarding       // Just registered — choose tracking mode
    case locked           // Valid token, but biometric lock is enabled and unverified
    case authenticated    // Token present (and unlocked, if applicable) — show main app
}

@MainActor
final class AppCoordinator: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var state: AppState = .loading
    /// Shown once on the login screen after an automatic sign-out.
    @Published var sessionNotice: String?
    private var cancellables = Set<AnyCancellable>()
    /// Wipes tokens and per-account device state. Injectable so unit tests (which run inside the
    /// app on the same simulator) don't sign the developer out of the real app.
    private let clearSession: () -> Void

    static let clearRealSession: () -> Void = {
        KeychainManager.shared.deleteToken()
        KeychainManager.shared.deleteRefreshToken()
        APIClient.shared.clearAccessToken()
        WidgetSnapshotStore.clear()
        // Per-account device state: the next account must not inherit these.
        CashReminderService.shared.cancel()
        PushRegistrationService.shared.forgetLocalToken()
        BiometricLockSettings.isEnabled = false
    }

    init(clearSession: @escaping () -> Void = AppCoordinator.clearRealSession) {
        self.clearSession = clearSession
        NotificationCenter.default.publisher(for: .sessionExpired)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.handleSessionExpired() }
            .store(in: &cancellables)
    }

    /// Refresh failed: sign out cleanly (no crash, no screens stuck on "Unauthorized").
    func handleSessionExpired() {
        guard state == .authenticated || state == .locked || state == .onboarding else { return }
        didLogout()
        sessionNotice = "Your session has expired. Please log in again.".localized
    }

    // Resolve the initial state on launch; parameters exist for tests.
    func checkAuthStatus(
        loadToken: () -> String? = { KeychainManager.shared.loadToken() },
        lockEnabled: () -> Bool = { BiometricLockSettings.isEnabled }
    ) {
        resolveInitialState(token: loadToken(), lockEnabled: lockEnabled())
    }

    /// The lock depends only on the user's setting; unlock falls back to the passcode.
    func resolveInitialState(token: String?, lockEnabled: Bool) {
        guard let token, !token.isEmpty else {
            state = .notAuthenticated
            return
        }
        APIClient.shared.setAccessToken(token)
        state = lockEnabled ? .locked : .authenticated
    }

    // MARK: Re-lock after background

    /// Re-lock after this long in the background.
    static let relockAfter: Duration = .seconds(30)
    /// Monotonic clock, so changing the system time cannot skip the lock.
    private var backgroundedAt: ContinuousClock.Instant?

    func appDidEnterBackground(now: ContinuousClock.Instant = ContinuousClock.now) {
        if state == .authenticated { backgroundedAt = now }
    }

    func appDidBecomeActive(
        now: ContinuousClock.Instant = ContinuousClock.now,
        lockEnabled: Bool = BiometricLockSettings.isEnabled
    ) {
        defer { backgroundedAt = nil }
        guard state == .authenticated, lockEnabled, let since = backgroundedAt else { return }
        let elapsed = since.duration(to: now)
        // A negative interval cannot happen on a monotonic clock; if it ever does, lock.
        guard elapsed >= Self.relockAfter || elapsed < .zero else { return }
        state = .locked
    }

    /// Prompts Face ID / Touch ID; advances to `.authenticated` on success.
    func unlockWithBiometrics() async {
        let reason = String(format: "Unlock %@ to access your finances".localized, AppConfig.appName)
        if await BiometricAuthManager.shared.authenticate(reason: reason) {
            state = .authenticated
        }
    }

    func didLogin() {
        sessionNotice = nil
        state = .authenticated
    }

    func didRegister() {
        state = .onboarding
    }

    func didCompleteOnboarding() {
        state = .authenticated
    }

    func didLogout() {
        clearSession()
        state = .notAuthenticated
    }

    /// Sign out from the lock screen: unregister push, revoke the refresh token, clear the session.
    func signOutFromLockScreen(
        unregisterPush: () async -> Void = { await PushRegistrationService.shared.unregister() },
        revokeSession: () async -> Void = { await LogoutUseCase().revokeSessionOnServer() }
    ) async {
        await unregisterPush()
        await revokeSession()
        didLogout()
    }
}
