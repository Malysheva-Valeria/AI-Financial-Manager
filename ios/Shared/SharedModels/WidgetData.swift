//
//  WidgetData.swift
//  Pet-IOS-Project
//
//  Snapshot the app writes for the widget. The widget never talks to the network or the
//  Keychain: it only shows the last figures the signed-in app stored in the App Group,
//  and the snapshot is wiped on logout / account deletion.
//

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
