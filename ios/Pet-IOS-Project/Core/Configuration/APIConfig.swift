//
//  APIConfig.swift
//  Pet-IOS-Project
//
//  API Configuration
//

import Foundation

struct APIConfig {
    /// Base API URL
    static let baseURL: String = {
        #if DEBUG
        return "http://localhost:8000/api/v1"
        #else
        return "https://api.financemanager.com/api/v1"
        #endif
    }()
    
    /// API timeout
    static let timeout: TimeInterval = 30.0
    
    /// API version
    static let version: String = "1.0"
}
