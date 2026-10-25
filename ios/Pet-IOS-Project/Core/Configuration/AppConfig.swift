//
//  AppConfig.swift
//  Pet-IOS-Project
//
//  Application Configuration
//

import Foundation

struct AppConfig {
    /// App name
    static let appName = "Finance Manager"
    
    /// App version
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    
    /// Environment — derived from the build configuration, not hardcoded.
    static let environment: Environment = {
        #if DEBUG
        return .development
        #else
        return .production
        #endif
    }()
    
    enum Environment {
        case development
        case staging
        case production
    }
}
