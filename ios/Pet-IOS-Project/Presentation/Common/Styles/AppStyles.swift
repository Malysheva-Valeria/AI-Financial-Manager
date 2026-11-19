// Shared UI styles.

import SwiftUI

// MARK: - Custom Text Field Style

struct DarkTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding()
            .background(Color.appInputBackground)
            .foregroundColor(.appTextPrimary)
            .tint(.appAccent)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.appBorder, lineWidth: 1)
            )
    }
}

// MARK: - Primary Button Style

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButton(configuration: configuration)
    }

    // Dimmed when disabled.
    private struct PrimaryButton: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding()
                .background(configuration.isPressed ? Color.appAccent.opacity(0.8) : Color.appAccent)
                .foregroundColor(.appOnAccent)
                .clipShape(Capsule())
                .shadow(color: Color.appAccent.opacity(isEnabled ? 0.35 : 0), radius: 12, x: 0, y: 6)
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
                .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

// MARK: - Secondary Button Style

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding()
            .background(Color.appSurfaceElevated)
            .foregroundColor(.appTextPrimary)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.appBorder, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Cards and backgrounds

extension View {
    /// Standard card: warm graphite, large continuous corners and a hairline border that is a
    /// little lighter at the top (the "glass edge" from the burgundy design).
    func appCard(cornerRadius: CGFloat = 22, padding: CGFloat = 20) -> some View {
        self
            .padding(padding)
            .background(Color.appSurface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(colors: [Color.white.opacity(0.10), Color.appBorder.opacity(0.6)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
            )
    }

    /// Highlighted card filled with the burgundy gradient (hero figures, banners).
    func appBurgundyCard(cornerRadius: CGFloat = 24, padding: CGFloat = 22) -> some View {
        self
            .padding(padding)
            .background(Color.appBurgundyCard)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: Color.appBurgundy.opacity(0.45), radius: 24, x: 0, y: 12)
    }
}

/// Screen background: near-black with a soft burgundy glow at the top.
struct BurgundyGlowBackground: View {
    var body: some View {
        ZStack {
            Color.appBackground
            RadialGradient(
                colors: [Color.appBurgundyDark.opacity(0.95), Color.appBackground.opacity(0)],
                center: .top,
                startRadius: 10,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Pull to refresh

extension View {
    /// Pull-to-refresh that is not cancelled by its own view update.
    func refreshableLoad(_ action: @escaping @MainActor () async -> Void) -> some View {
        refreshable { await Task { await action() }.value }
    }
}
