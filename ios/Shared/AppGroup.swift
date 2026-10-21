//
//  AppGroup.swift
//  Pet-IOS-Project
//
//  Shared between the app and the widget extension.
//

import Foundation

enum AppGroup {
    static let identifier = "group.com.MalyshevaValeria.Pet-IOS-Project"

    static var defaults: UserDefaults? { UserDefaults(suiteName: identifier) }
}
