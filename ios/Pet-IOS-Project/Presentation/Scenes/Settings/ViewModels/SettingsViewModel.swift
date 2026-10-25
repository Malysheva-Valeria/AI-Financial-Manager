//
//  SettingsViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class SettingsViewModel: ObservableObject {
    nonisolated deinit {}

    @Published var trackingMode: TrackingMode = .manual
    @Published var monobankToken: String = ""
    /// Mirrors the server value (loaded in loadProfile); was hard-coded `true` and never saved.
    @Published var cashReminder: Bool = false
    @Published var isSavingReminder = false
    /// Mode as stored on the server; the picker may differ until the user saves.
    @Published private(set) var serverMode: TrackingMode = .manual
    /// Profile failed to load: Save stays disabled so defaults can't overwrite the real settings.
    @Published var profileError: String?
    @Published private(set) var profileLoaded = false
    @Published var saveSucceeded = false
    @Published var isLoggingOut = false
    @Published var reminderError: String?
    @Published var isLoading: Bool = false
    @Published var isLoggedOut: Bool = false
    @Published var userEmail: String = ""
    @Published var saveError: String?
    @Published var deleteError: String?
    @Published var isDeletingAccount: Bool = false
    @Published private(set) var biometricLockEnabled: Bool = BiometricLockSettings.isEnabled
    @Published private(set) var isCheckingBiometrics = false
    @Published var biometricError: String?

    /// Face ID / Touch ID prompt; injected for tests.
    private let authenticateBiometrics: (String) async -> Bool

    let canUseBiometrics = BiometricAuthManager.shared.canUseBiometrics
    var biometryName: String { BiometricAuthManager.shared.availableBiometry.displayName }

    private let logoutUseCase: LogoutUseCase
    private let userRepository: UserRepositoryProtocol
    private let reminders: CashReminderService

    init() {
        self.logoutUseCase = LogoutUseCase()
        self.userRepository = UserRepository()
        self.reminders = .shared
        self.authenticateBiometrics = { await BiometricAuthManager.shared.authenticate(reason: $0) }
    }

    init(logoutUseCase: LogoutUseCase, userRepository: UserRepositoryProtocol,
         reminders: CashReminderService = .shared,
         authenticateBiometrics: @escaping (String) async -> Bool = { _ in false }) {
        self.logoutUseCase = logoutUseCase
        self.userRepository = userRepository
        self.reminders = reminders
        self.authenticateBiometrics = authenticateBiometrics
    }

    /// Turning the lock on asks for Face ID first: before, it switched on without checking that
    /// the person holding the phone can pass it. A failed or cancelled check leaves it off.
    /// Turning it off needs no check (the app is already unlocked).
    func setBiometricLock(_ enabled: Bool) async {
        guard enabled != biometricLockEnabled, !isCheckingBiometrics else { return }
        biometricError = nil
        if enabled {
            isCheckingBiometrics = true
            let reason = String(format: "Confirm with %@ to turn on the lock".localized, biometryName)
            let passed = await authenticateBiometrics(reason)
            isCheckingBiometrics = false
            guard passed else {
                biometricError = String(format: "%@ check failed. The lock stays off.".localized, biometryName)
                return
            }
        }
        biometricLockEnabled = enabled
        BiometricLockSettings.isEnabled = enabled
    }

    func loadProfile() async {
        profileError = nil
        do {
            let profile = try await userRepository.getCurrentUser()
            userEmail = profile.email
            trackingMode = profile.trackingMode
            serverMode = profile.trackingMode
            cashReminder = profile.cashReminderEnabled
            profileLoaded = true
        } catch {
            // Used to be swallowed: the screen then showed defaults and Save could overwrite the
            // user's real mode with "manual".
            profileError = error.userMessage(fallback: "Couldn't load your profile.".localized)
        }
    }

    var isMonobankConnected: Bool { serverMode == .autoMono }

    /// Something to save: a different mode, or a (new) token while in Monobank mode.
    var hasChanges: Bool {
        trackingMode != serverMode
            || (trackingMode == .autoMono && !monobankToken.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    /// Toggle handler: saves only the reminder flag, then (un)schedules the local notification.
    /// On any failure the switch goes back to its previous position with an explanation.
    func setCashReminder(_ enabled: Bool) async {
        guard enabled != cashReminder, !isSavingReminder else { return }
        let previous = cashReminder
        cashReminder = enabled          // optimistic: the switch moves immediately
        isSavingReminder = true
        reminderError = nil
        defer { isSavingReminder = false }

        // Ask for notification permission before saving "on", so we never store a reminder
        // the user cannot receive.
        if enabled, trackingMode == .manual,
           await reminders.apply(enabled: true, mode: trackingMode, askPermission: true) == .permissionDenied {
            cashReminder = previous
            reminderError = "Allow notifications for this app in iOS Settings to get the reminder.".localized
            return
        }

        do {
            let saved = try await userRepository.updateCashReminder(enabled: enabled)
            cashReminder = saved
            await reminders.apply(enabled: saved, mode: trackingMode, askPermission: false)
        } catch {
            cashReminder = previous
            await reminders.apply(enabled: previous, mode: trackingMode, askPermission: false)
            reminderError = String(format: "Couldn't save the reminder: %@".localized, error.localizedDescription)
        }
    }

    func saveSettings() {
        Task { await save() }
    }

    func save() async {
        guard profileLoaded, hasChanges, !isLoading else { return }
        let token = monobankToken.trimmingCharacters(in: .whitespacesAndNewlines)
        // Switching to Monobank needs a token; the API would answer 400 anyway.
        if trackingMode == .autoMono, serverMode != .autoMono, token.isEmpty {
            saveError = "Please enter your Monobank token".localized
            return
        }
        isLoading = true
        saveError = nil
        saveSucceeded = false
        defer { isLoading = false }
        do {
            try await userRepository.updateSettings(
                trackingMode: trackingMode,
                monobankToken: trackingMode == .autoMono ? token : nil
            )
            serverMode = trackingMode
            monobankToken = ""            // don't keep the secret in memory
            saveSucceeded = true
            // Monobank mode needs no cash reminder; switching back to manual restores it.
            await reminders.apply(enabled: cashReminder, mode: trackingMode, askPermission: false)
        } catch {
            saveError = error.monobankUserMessage
        }
    }

    func logout() async {
        isLoggingOut = true
        do {
            try await logoutUseCase.execute()
        } catch {
            // Always signal logout even on error
        }
        isLoggedOut = true
        isLoggingOut = false
    }

    func deleteAccount() async {
        isDeletingAccount = true
        deleteError = nil
        do {
            // Unregister the push token while the account (and its auth) still exists;
            // afterwards the DELETE device-token call can only fail with 401.
            await PushRegistrationService.shared.unregister()
            try await userRepository.deleteAccount()
            // The account is gone: any further call (logout unregistering the token again) only
            // earns a 401, which used to show "Your session has expired" after a deliberate delete.
            PushRegistrationService.shared.forgetLocalToken()
            try? await logoutUseCase.execute()
            isLoggedOut = true
        } catch {
            deleteError = error.userMessage(fallback: "Failed to delete account. Please try again.".localized)
        }
        isDeletingAccount = false
    }
}
