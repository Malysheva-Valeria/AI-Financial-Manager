//
//  AppStyles.swift
//  Pet-IOS-Project
//
//  Common UI Styles
//

import SwiftUI

// MARK: - Custom Text Field Style

struct DarkTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding()
            .background(Color.appInputBackground)
            .foregroundColor(.appTextPrimary)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.appBorder, lineWidth: 1)
            )
    }
}

// MARK: - Primary Button Style

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButton(configuration: configuration)
    }

    // A disabled button used to look exactly like an enabled one, so tapping "Save" with an
    // invalid form silently did nothing. Dim it when `.disabled(true)` is in effect.
    private struct PrimaryButton: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity)
                .padding()
                .background(configuration.isPressed ? Color.appAccent.opacity(0.8) : Color.appAccent)
                .foregroundColor(.appBackground)
                .cornerRadius(8)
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
            .background(Color.appSurface)
            .foregroundColor(.appTextPrimary)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.appBorder, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Pull to refresh

extension View {
    /// Pull-to-refresh whose loading survives the view update it causes. With plain `.refreshable`,
    /// setting `isLoading = true` re-rendered the screen, SwiftUI cancelled the refresh task and
    /// the cancelled request was shown as "Network error" without ever reaching the server.
    func refreshableLoad(_ action: @escaping @MainActor () async -> Void) -> some View {
        refreshable { await Task { await action() }.value }
    }
}
