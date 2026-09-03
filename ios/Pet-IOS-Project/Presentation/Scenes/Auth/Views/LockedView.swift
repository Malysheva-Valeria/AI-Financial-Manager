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

                Text("\(AppConfig.appName) is locked")
                    .font(.headline)
                    .foregroundColor(.appTextPrimary)

                if didFail {
                    Text("Authentication failed. Try again.")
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
                    Text("Unlock with \(biometryName)")
                        .fontWeight(.semibold)
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 40)
            }
        }
        .task {
            await coordinator.unlockWithBiometrics()
        }
    }
}
