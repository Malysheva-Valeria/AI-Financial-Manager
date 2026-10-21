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
    func register(token: String) async throws
    func unregister(token: String) async throws
}

struct DeviceTokenEndpoint: DeviceTokenAPI {
    private let client = APIClient.shared

    func register(token: String) async throws {
        struct Body: Codable { let token: String; let language: String }
        struct Empty: Codable {}
        let _: Empty = try await client.request(
            "/users/me/device-token", method: .post, body: Body(token: token, language: Self.deviceLanguage)
        )
    }

    /// Push texts exist in Ukrainian and English; anything else falls back to English.
    static var deviceLanguage: String {
        (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("uk") ? "uk" : "en"
    }

    func unregister(token: String) async throws {
        struct Empty: Codable {}
        let _: Empty = try await client.request("/users/me/device-token?token=\(token)", method: .delete)
    }
}

final class PushRegistrationService {
    static let shared = PushRegistrationService()

    private let api: DeviceTokenAPI
    private let defaults: UserDefaults
    private static let tokenKey = "push.deviceToken"

    init(api: DeviceTokenAPI = DeviceTokenEndpoint(), defaults: UserDefaults = .standard) {
        self.api = api
        self.defaults = defaults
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
        try? await api.register(token: token)
    }

    /// Stop pushes to this device for the current account (call BEFORE clearing auth tokens).
    func unregister() async {
        guard let token = defaults.string(forKey: Self.tokenKey) else { return }
        try? await api.unregister(token: token)
        defaults.removeObject(forKey: Self.tokenKey)
    }
}
