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
        return "http://localhost:8000/api/v1"
        #else
        return Bundle.main.object(forInfoDictionaryKey: "APIBaseURLRelease") as? String
            ?? "https://api.financemanager.com/api/v1"
        #endif
    }()
    
    /// API timeout
    static let timeout: TimeInterval = 30.0
    
    /// API version
    static let version: String = "1.0"
}
