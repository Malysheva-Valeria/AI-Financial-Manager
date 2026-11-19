// Burgundy palette: black, graphite, white and a burgundy accent.

import SwiftUI

extension Color {
    // MARK: - Backgrounds

    /// Near-black screen background
    static let appBackground = Color(hex: "#0A0A0B")

    /// Cards and surfaces (warm graphite, a touch of burgundy in the grey)
    static let appSurface = Color(hex: "#1A1617")

    /// Raised elements on a card: icon circles, chips, toasts
    static let appSurfaceElevated = Color(hex: "#262022")

    /// Input field background
    static let appInputBackground = Color(hex: "#211B1D")

    /// Subtle borders and dividers
    static let appBorder = Color(hex: "#33292C")

    // MARK: - Burgundy

    /// Main accent: buttons, selected tab, progress, links.
    /// ~4.6:1 on black and ~4.6:1 with white text on it (both pass for small text).
    static let appAccent = Color(hex: "#D43A55")

    /// Deep burgundy for gradients and filled cards
    static let appBurgundy = Color(hex: "#7A1A2B")

    /// Very dark burgundy for the glow at the top of screens
    static let appBurgundyDark = Color(hex: "#3D0D17")

    /// Content (text, icons, spinners) placed ON the accent colour
    static let appOnAccent = Color(hex: "#FFFFFF")

    // MARK: - Text

    /// White primary text
    static let appTextPrimary = Color(hex: "#FFFFFF")

    /// Secondary text (~7:1 on the cards)
    static let appTextSecondary = Color(hex: "#ABA3A5")

    /// Tertiary text (~5:1 on the cards; small text needs 4.5:1)
    static let appTextTertiary = Color(hex: "#8F8789")

    /// Decorative icons in empty states (not text)
    static let appIconMuted = Color(hex: "#5C5154")

    // MARK: - States

    /// Income and success
    static let appSuccess = Color(hex: "#3CCB7F")

    /// Errors and "over budget"
    static let appError = Color(hex: "#FF5C70")

    // MARK: - Budget categories (50/30/20)

    static let needsColor = Color(hex: "#D43A55")      // burgundy red
    static let wantsColor = Color(hex: "#E89AA8")      // rose
    static let savingsColor = Color(hex: "#EFE6DC")    // ivory

    // MARK: - Gradients

    /// Burgundy card fill (hero card, highlighted banners)
    static let appBurgundyCard = LinearGradient(
        colors: [Color(hex: "#5C1222"), Color(hex: "#2A0D14")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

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
