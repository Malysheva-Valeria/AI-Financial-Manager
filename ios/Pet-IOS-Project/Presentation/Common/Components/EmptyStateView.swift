//
//  EmptyStateView.swift
//  Pet-IOS-Project
//
//  Empty State Component
//

import SwiftUI

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 60))
                .foregroundColor(.appTextSecondary)
                .accessibilityHidden(true)

            // Explicit colours: the system default was black on the app's black background.
            Text(title.localized)
                .font(.headline)
                .foregroundColor(.appTextPrimary)

            Text(message.localized)
                .font(.subheadline)
                .foregroundColor(.appTextSecondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

// MARK: - Error state with Retry

/// Full-area error for a screen that has nothing to show yet: message + "Retry" button.
struct ErrorStateView: View {
    let message: String
    let retry: () async -> Void
    @State private var isRetrying = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundColor(.appTextSecondary)
                .accessibilityHidden(true)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.appTextPrimary)
                .multilineTextAlignment(.center)
            Button {
                Task {
                    isRetrying = true
                    await retry()
                    isRetrying = false
                }
            } label: {
                if isRetrying { ProgressView().tint(.appBackground) } else { Text("Retry".localized).fontWeight(.semibold) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .frame(maxWidth: 220)
            .disabled(isRetrying)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

extension Error {
    /// Text for the user: our NetworkError/ValidationError messages, otherwise the given fallback.
    func userMessage(fallback: String) -> String {
        if let localized = self as? LocalizedError, let text = localized.errorDescription { return text }
        return fallback
    }
}

/// Compact error row for screens that still have (stale) data to show.
struct InlineErrorBanner: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.appError)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .foregroundColor(.appTextPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry".localized) { Task { await retry() } }
                .font(.footnote.weight(.semibold))
                .tint(.appAccent)
        }
        .padding(12)
        .background(Color.appSurface)
        .cornerRadius(10)
    }
}
