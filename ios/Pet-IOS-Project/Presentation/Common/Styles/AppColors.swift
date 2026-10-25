//
//  AppColors.swift
//  Pet-IOS-Project
//
//  Monochrome Gray Palette
//

import SwiftUI

extension Color {
    // MARK: - Grayscale Palette
    
    /// Pure black background
    static let appBackground = Color(hex: "#000000")
    
    /// Dark gray for cards and surfaces
    static let appSurface = Color(hex: "#181818")
    
    /// Light gray accent (replaces ivory)
    static let appAccent = Color(hex: "#D0D0D0")
    
    // MARK: - Text Colors
    
    /// White primary text
    static let appTextPrimary = Color(hex: "#FFFFFF")
    
    /// Light gray secondary text
    static let appTextSecondary = Color(hex: "#A8A8A8")
    
    /// Mid gray tertiary text
    // #707070 was ~3.6:1 on the #181818 cards; #8E8E8E is ~5.4:1 (small text needs 4.5:1).
    static let appTextTertiary = Color(hex: "#8E8E8E")
    
    // MARK: - UI Elements
    
    /// Subtle borders
    static let appBorder = Color(hex: "#383838")
    
    /// Input field background
    static let appInputBackground = Color(hex: "#202020")
    
    /// Success state (light gray)
    static let appSuccess = Color(hex: "#B0B0B0")
    
    /// Error state (darker gray)
    // #606060 on black was ~3.5:1, below the 4.5:1 needed for small error text.
    static let appError = Color(hex: "#A0A0A0")
    
    // MARK: - Budget Category Colors (Grayscale)
    
    static let needsColor = Color(hex: "#909090")      // Mid gray for Needs
    static let wantsColor = Color(hex: "#B0B0B0")      // Light gray for Wants
    static let savingsColor = Color(hex: "#D0D0D0")    // Very light gray for Savings
    
    // MARK: - Helper Initializer
    
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue:  Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
