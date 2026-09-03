//
//  ModeSelectionView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct ModeSelectionView: View {
    @ObservedObject var viewModel: OnboardingViewModel

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            VStack(spacing: 32) {
                Spacer()

                // Header
                VStack(spacing: 12) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 64))
                        .foregroundColor(.appAccent)

                    Text("How would you like to track?")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.appTextPrimary)
                        .multilineTextAlignment(.center)

                    Text("You can change this anytime in Settings")
                        .font(.subheadline)
                        .foregroundColor(.appTextSecondary)
                }
                .padding(.horizontal, 24)

                // Mode buttons
                VStack(spacing: 12) {
                    TrackingModeOptionButton(
                        mode: .manual,
                        isSelected: viewModel.selectedMode == .manual,
                        action: { viewModel.selectedMode = .manual }
                    )
                    TrackingModeOptionButton(
                        mode: .autoMono,
                        isSelected: viewModel.selectedMode == .autoMono,
                        action: { viewModel.selectedMode = .autoMono }
                    )
                }
                .padding(.horizontal, 24)

                if let error = viewModel.error {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.appError)
                        .padding(.horizontal, 24)
                }

                Button(action: {
                    Task { await viewModel.confirmMode() }
                }) {
                    if viewModel.isLoading {
                        ProgressView().tint(.appBackground)
                    } else {
                        Text("Continue").fontWeight(.semibold)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 24)
                .disabled(viewModel.isLoading)

                Spacer()
            }
        }
        .navigationTitle("Setup")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(false)
    }
}

// MARK: - Tracking Mode Option Button

struct TrackingModeOptionButton: View {
    let mode: TrackingMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: mode.iconName)
                    .font(.title2)
                    .frame(width: 40)

                VStack(alignment: .leading, spacing: 4) {
                    Text(mode.displayName)
                        .font(.headline)
                        .foregroundColor(isSelected ? .appBackground : .appTextPrimary)

                    Text(mode.description)
                        .font(.caption)
                        .foregroundColor(isSelected ? .appBackground.opacity(0.8) : .appTextSecondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(isSelected ? .appBackground : .appAccent)
                }
            }
            .padding(16)
            .background(isSelected ? Color.appAccent : Color.appSurface)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.appAccent : Color.appBorder, lineWidth: isSelected ? 0 : 1)
            )
        }
        .foregroundColor(isSelected ? .appBackground : .appTextPrimary)
    }
}

#Preview {
    ModeSelectionView(viewModel: OnboardingViewModel())
}
