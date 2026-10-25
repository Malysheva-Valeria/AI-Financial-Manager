//
//  PushRegistrationService.swift
//  Pet-IOS-Project
//
//  Asks for notification permission, registers with APNs and keeps the backend's copy of this
//  device's token in sync. Needs the "Push Notifications" capability (aps-environment
//  entitlement) enabled in Xcode before iOS will hand out a token; without it registration
//  fails quietly and the app keeps working.
//

import Foundation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

protocol DeviceTokenAPI {
    func register(token: String, language: String) async throws
    func unregister(token: String) async throws
}

struct DeviceTokenEndpoint: DeviceTokenAPI {
    private let client = APIClient.shared

    func register(token: String, language: String) async throws {
        struct Body: Codable { let token: String; let language: String }
        struct Empty: Codable {}
        let _: Empty = try await client.request(
            "/users/me/device-token", method: .post, body: Body(token: token, language: language)
        )
    }

    /// The language the app UI is actually shown in (per-app language from iOS Settings, or the
    /// system one if the app has it). Push texts exist in Ukrainian and English only.
    /// `Locale.preferredLanguages` was the system list, so an English app on a Ukrainian phone
    /// got Ukrainian pushes.
    static var appLanguage: String {
        (Bundle.main.preferredLocalizations.first ?? "en").lowercased().hasPrefix("uk") ? "uk" : "en"
    }

    func unregister(token: String) async throws {
        struct Empty: Codable {}
        let _: Empty = try await client.request("/users/me/device-token?token=\(token)", method: .delete)
    }
}

final class PushRegistrationService {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    static let shared = PushRegistrationService()

    private let api: DeviceTokenAPI
    private let defaults: UserDefaults
    private let language: () -> String
    private static let tokenKey = "push.deviceToken"
    /// Language the backend last accepted for the stored token.
    private static let languageKey = "push.deviceTokenLanguage"

    init(api: DeviceTokenAPI = DeviceTokenEndpoint(), defaults: UserDefaults = .standard,
         language: @escaping () -> String = { DeviceTokenEndpoint.appLanguage }) {
        self.api = api
        self.defaults = defaults
        self.language = language
    }

    static func hexString(from token: Data) -> String {
        token.map { String(format: "%02x", $0) }.joined()
    }

    /// Ask once (iOS remembers the answer) and, if allowed, register with APNs.
    @MainActor
    func requestAuthorizationAndRegister() async {
        let center = UNUserNotificationCenter.current()
        guard let granted = try? await center.requestAuthorization(options: [.alert, .sound, .badge]), granted else { return }
        #if canImport(UIKit)
        UIApplication.shared.registerForRemoteNotifications()
        #endif
    }

    /// Called from the app delegate with the raw APNs token.
    func didRegister(deviceToken: Data) async {
        let token = Self.hexString(from: deviceToken)
        defaults.set(token, forKey: Self.tokenKey)
        await register(token: token)
    }

    /// iOS restarts the app after its language is changed in Settings. APNs may not hand out a new
    /// token then, so the stored one is sent again whenever the language differs from the last
    /// one the backend accepted (also retries a registration that failed earlier).
    func syncLanguageIfNeeded() async {
        guard let token = defaults.string(forKey: Self.tokenKey),
              defaults.string(forKey: Self.languageKey) != language() else { return }
        await register(token: token)
    }

    private func register(token: String) async {
        let lang = language()
        do {
            try await api.register(token: token, language: lang)
            defaults.set(lang, forKey: Self.languageKey)
        } catch {
            defaults.removeObject(forKey: Self.languageKey)   // try again on the next sync
        }
    }

    /// Drop the stored token without calling the API (session already invalid / account deleted).
    func forgetLocalToken() {
        defaults.removeObject(forKey: Self.tokenKey)
        defaults.removeObject(forKey: Self.languageKey)
    }

    /// Stop pushes to this device for the current account (call BEFORE clearing auth tokens).
    func unregister() async {
        guard let token = defaults.string(forKey: Self.tokenKey) else { return }
        try? await api.unregister(token: token)
        defaults.removeObject(forKey: Self.tokenKey)
        defaults.removeObject(forKey: Self.languageKey)
    }
}
