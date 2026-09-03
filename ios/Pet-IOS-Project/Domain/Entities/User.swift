//
//  User.swift
//  Pet-IOS-Project
//
//  Domain Entity - User
//

import Foundation

/// User domain entity (pure business logic, framework-independent)
struct User: Identifiable, Codable, Equatable {
    /// Unique identifier (backend int serialized as string)
    let id: String
    
    /// Email (login)
    let email: String
    
    /// Tracking mode (AUTO or MANUAL)
    var trackingMode: TrackingMode
    
    /// Monobank token (encrypted, only for AUTO mode)
    var monobankToken: String?
    
    /// Monobank account ID (white jar account)
    var monobankAccountId: String?
    
    /// Cash reminder enabled (21:00 notification)
    var cashReminderEnabled: Bool
    
    /// Premium subscription status
    var isPremium: Bool
    
    /// Account creation date
    let createdAt: Date
    
    // MARK: - Initialization
    
    init(
        id: String = UUID().uuidString,
        email: String,
        trackingMode: TrackingMode = .manual,
        monobankToken: String? = nil,
        monobankAccountId: String? = nil,
        cashReminderEnabled: Bool = false,
        isPremium: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.email = email
        self.trackingMode = trackingMode
        self.monobankToken = monobankToken
        self.monobankAccountId = monobankAccountId
        self.cashReminderEnabled = cashReminderEnabled
        self.isPremium = isPremium
        self.createdAt = createdAt
    }
    
    // MARK: - Business Logic
    
    /// Check if user can access AI Advisor (Premium feature)
    func canAccessAIAdvisor() -> Bool {
        return isPremium
    }
    
    /// Check if user has auto-tracking enabled
    func hasAutoTracking() -> Bool {
        return trackingMode == .autoMono && monobankToken != nil
    }
    
    /// Switch to manual mode (clears bank data)
    mutating func switchToManualMode() {
        trackingMode = .manual
        monobankToken = nil
        monobankAccountId = nil
    }
    
    /// Switch to auto mode (requires token)
    mutating func switchToAutoMode(token: String, accountId: String) {
        trackingMode = .autoMono
        monobankToken = token
        monobankAccountId = accountId
    }
    
    /// Enable premium features
    mutating func activatePremium() {
        isPremium = true
    }
    
    /// Disable premium features
    mutating func deactivatePremium() {
        isPremium = false
    }
    
    /// Toggle cash reminder
    mutating func toggleCashReminder() {
        cashReminderEnabled.toggle()
    }
}

// MARK: - Validation

extension User {
    /// Validate email format
    var isValidEmail: Bool {
        let emailRegex = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}"
        let emailPredicate = NSPredicate(format: "SELF MATCHES %@", emailRegex)
        return emailPredicate.evaluate(with: email)
    }
    
    /// Check if user setup is complete
    var isSetupComplete: Bool {
        if trackingMode == .autoMono {
            return monobankToken != nil && monobankAccountId != nil
        }
        return true
    }
}
