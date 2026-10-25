//
//  TrackingMode.swift
//  Pet-IOS-Project
//
//  Domain Value Object - Tracking Mode
//

import Foundation

/// User's financial tracking mode
enum TrackingMode: String, Codable, CaseIterable {
    /// Automatic tracking via Monobank API
    case autoMono = "AUTO_MONO"
    
    /// Manual entry by user (full privacy)
    case manual = "MANUAL"
    
    // MARK: - Business Logic
    
    /// Check if mode is automatic
    var isAutomatic: Bool {
        return self == .autoMono
    }
    
    /// Check if mode requires bank token
    var requiresBankToken: Bool {
        return self == .autoMono
    }
    
    /// Human-readable display name
    var displayName: String {
        switch self {
        case .autoMono: return "Automatic (Monobank)".localized
        case .manual: return "Manual".localized
        }
    }
    
    /// Description for UI
    var description: String {
        switch self {
        case .autoMono:
            return "Transactions sync automatically from your Monobank account".localized
        case .manual:
            return "Add transactions manually. Full privacy, no bank connection".localized
        }
    }
    
    /// Icon for UI
    var iconName: String {
        switch self {
        case .autoMono: return "arrow.triangle.2.circlepath"
        case .manual: return "hand.tap.fill"
        }
    }
    
    /// Privacy level (for user information)
    var privacyLevel: String {
        switch self {
        case .autoMono: return "Bank connection required".localized
        case .manual: return "Maximum privacy".localized
        }
    }
}
