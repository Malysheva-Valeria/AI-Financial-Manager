// Snapshot the app writes for the widget; wiped on logout.

import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

struct WidgetSnapshot: Codable, Equatable {
    var dailyAllowance: Double
    var currency: String
    var daysLeft: Int
    var remainingPool: Double
    var goalName: String?
    var goalProgress: Double?
    var updatedAt: Date

    static let placeholder = WidgetSnapshot(
        dailyAllowance: 640, currency: "UAH", daysLeft: 12, remainingPool: 7680,
        goalName: "Vacation", goalProgress: 0.4, updatedAt: Date()
    )
}

extension WidgetSnapshot {
    /// The API's calendar: its "today" (and so the daily figure) changes at Kyiv midnight.
    static var serverCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Kyiv") ?? .current
        return calendar
    }

    /// True only on the day the snapshot was computed.
    func isCurrent(at now: Date = Date(), calendar: Calendar = WidgetSnapshot.serverCalendar) -> Bool {
        calendar.isDate(updatedAt, inSameDayAs: now)
    }

    /// When this snapshot stops being current: the start of the next day after `updatedAt`.
    func expiresAt(calendar: Calendar = WidgetSnapshot.serverCalendar) -> Date {
        let startOfDay = calendar.startOfDay(for: updatedAt)
        return calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? updatedAt.addingTimeInterval(86_400)
    }
}

enum WidgetSnapshotStore {
    private static let key = "widget.snapshot.v1"

    static func save(_ snapshot: WidgetSnapshot, defaults: UserDefaults? = AppGroup.defaults) {
        guard let defaults, let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    static func load(defaults: UserDefaults? = AppGroup.defaults) -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func clear(defaults: UserDefaults? = AppGroup.defaults) {
        defaults?.removeObject(forKey: key)
        reloadWidgets()
    }

    /// Stores the snapshot and asks WidgetKit to redraw.
    static func publish(_ snapshot: WidgetSnapshot) {
        save(snapshot)
        reloadWidgets()
    }

    private static func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
