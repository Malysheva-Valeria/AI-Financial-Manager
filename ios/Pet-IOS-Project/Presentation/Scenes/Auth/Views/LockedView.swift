//
//  LockedView.swift
//  Pet-IOS-Project
//
//  Shown when a valid session exists but biometric lock hasn't been
//  cleared yet for this launch.
//

import SwiftUI

struct LockedView: View {
    @EnvironmentObject var coordinator: AppCoordinator
    @State private var didFail = false
    /// Signing out first calls the server (push token, refresh token) — up to the network timeout
    /// on a bad connection. Show it and ignore repeated taps meanwhile (ARCH-15).
    @State private var isSigningOut = false

    private var biometryName: String {
        BiometricAuthManager.shared.availableBiometry.displayName
    }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            VStack(spacing: 24) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 48))
                    .foregroundColor(.appAccent)

                Text(String(format: "locked_title_format".localized, AppConfig.appName))
                    .font(.headline)
                    .foregroundColor(.appTextPrimary)

                if didFail {
                    Text("Authentication failed. Try again.".localized)
                        .font(.caption)
                        .foregroundColor(.appError)
                }

                Button {
                    Task {
                        didFail = false
                        await coordinator.unlockWithBiometrics()
                        if coordinator.state == .locked {
                            didFail = true
                        }
                    }
                } label: {
                    Text(String(format: "unlock_with_format".localized, biometryName))
                        .fontWeight(.semibold)
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 40)
                .disabled(isSigningOut)

                // Without this a user whose Face ID keeps failing had no way past this screen.
                if isSigningOut {
                    ProgressView()
                        .tint(.appAccent)
                } else {
                    Button("Log in with password".localized) {
                        guard !isSigningOut else { return }
                        isSigningOut = true
                        Task {
                            await coordinator.signOutFromLockScreen()
                            isSigningOut = false
                        }
                    }
                        .font(.subheadline)
                        .foregroundColor(.appTextSecondary)
                }
            }
        }
        .task {
            await coordinator.unlockWithBiometrics()
            if coordinator.state == .locked { didFail = true }
        }
    }
}
