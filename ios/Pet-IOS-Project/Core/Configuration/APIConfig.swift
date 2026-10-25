//
//  APIConfig.swift
//  Pet-IOS-Project
//
//  API Configuration
//

import Foundation

struct APIConfig {
    /// Base API URL. In Release builds this comes from Production.xcconfig
    /// (via the APIBaseURLRelease Info.plist key) rather than being hardcoded
    /// in source, so it can change without a code change.
    static let baseURL: String = {
        #if DEBUG
        // Debug-only override (simctl launch with SIMCTL_CHILD_API_BASE_URL=...), used to route
        // the app through a local proxy that times or slows requests during manual testing.
        if let override = ProcessInfo.processInfo.environment["API_BASE_URL"], !override.isEmpty {
            return override
        }
        return "http://localhost:8000/api/v1"
        #else
        // Release talks to the API over HTTPS only (there are no ATS exceptions): a missing or
        // non-https value from Production.xcconfig falls back to the built-in https address.
        let fallback = "https://api.financemanager.com/api/v1"
        guard let configured = Bundle.main.object(forInfoDictionaryKey: "APIBaseURLRelease") as? String,
              configured.lowercased().hasPrefix("https://") else { return fallback }
        return configured
        #endif
    }()
    
    /// API timeout
    static let timeout: TimeInterval = 30.0
    
    /// API version
    static let version: String = "1.0"
}
