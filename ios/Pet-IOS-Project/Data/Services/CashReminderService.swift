//
//  CashReminderService.swift
//  Pet-IOS-Project
//
//  Daily local reminder to log cash spending. Purely on-device (UNUserNotificationCenter):
//  the server only stores the on/off flag. It fires at 21:00 while the flag is on AND the
//  user tracks manually — in Monobank mode card spending syncs by itself, so it is cancelled.
//

import Foundation
import UserNotifications

/// The slice of UNUserNotificationCenter the reminder needs, so tests can use a fake.
protocol LocalNotificationScheduling {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization() async -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removePendingRequests(withIdentifiers ids: [String])
}

struct SystemNotificationScheduler: LocalNotificationScheduling {
    private var center: UNUserNotificationCenter { .current() }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    func removePendingRequests(withIdentifiers ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

final class CashReminderService {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    static let shared = CashReminderService()

    static let requestIdentifier = "cash-reminder.daily"
    static let hour = 21

    enum Outcome: Equatable {
        case scheduled
        case cancelled
        /// The user has not allowed notifications (or declined the prompt): nothing is scheduled.
        case permissionDenied
    }

    private let scheduler: LocalNotificationScheduling
    private let userRepository: UserRepositoryProtocol

    init(scheduler: LocalNotificationScheduling = SystemNotificationScheduler(),
         userRepository: UserRepositoryProtocol = UserRepository()) {
        self.scheduler = scheduler
        self.userRepository = userRepository
    }

    /// Brings the pending notification in line with the desired state.
    /// - Parameter askPermission: show the system prompt if the user has not decided yet.
    @discardableResult
    func apply(enabled: Bool, mode: TrackingMode, askPermission: Bool) async -> Outcome {
        guard enabled, mode == .manual else {
            cancel()
            return .cancelled
        }

        let status = await scheduler.authorizationStatus()
        var allowed = [.authorized, .provisional, .ephemeral].contains(status)
        if !allowed, status == .notDetermined, askPermission {
            allowed = await scheduler.requestAuthorization()
        }
        guard allowed else {
            cancel()
            return .permissionDenied
        }

        cancel() // replace, never duplicate
        try? await scheduler.add(Self.makeRequest())
        return .scheduled
    }

    func cancel() {
        scheduler.removePendingRequests(withIdentifiers: [Self.requestIdentifier])
    }

    /// After login / app start: restore the reminder from the value stored on the server.
    func syncFromServer() async {
        guard let user = try? await userRepository.getCurrentUser() else { return }
        await apply(enabled: user.cashReminderEnabled, mode: user.trackingMode, askPermission: true)
    }

    static func makeRequest() -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Cash spending".localized
        content.body = "Don't forget to log today's cash expenses.".localized
        content.sound = .default

        var time = DateComponents()
        time.hour = hour
        time.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        return UNNotificationRequest(identifier: requestIdentifier, content: content, trigger: trigger)
    }
}
