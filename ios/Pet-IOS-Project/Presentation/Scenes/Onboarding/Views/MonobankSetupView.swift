//
//  MonobankSetupView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct MonobankSetupView: View {
    @ObservedObject var viewModel: OnboardingViewModel

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 32) {
                    Spacer(minLength: 40)

                    // Header
                    VStack(spacing: 12) {
                        Image(systemName: "banknote.fill")
                            .font(.system(size: 64))
                            .foregroundColor(.appAccent)

                        Text("Connect Monobank")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.appTextPrimary)

                        Text("Enter your Monobank API token to enable automatic transaction sync.")
                            .font(.subheadline)
                            .foregroundColor(.appTextSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }

                    // Token input
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Monobank API Token")
                            .font(.subheadline)
                            .foregroundColor(.appTextSecondary)

                        // SecureField (as in Settings): the token gives read access to the bank account.
                        SecureField("", text: $viewModel.monobankToken)
                            .textFieldStyle(DarkTextFieldStyle())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Text("Find it in: Monobank app → Settings → Other → API")
                            .font(.caption)
                            .foregroundColor(.appTextSecondary)
                    }
                    .padding(.horizontal, 24)

                    if let error = viewModel.error {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.appError)
                            .padding(.horizontal, 24)
                    }

                    // Actions
                    VStack(spacing: 12) {
                        Button(action: {
                            Task { await viewModel.saveMonobankToken() }
                        }) {
                            if viewModel.isLoading {
                                ProgressView().tint(.appBackground)
                            } else {
                                Text("Connect").fontWeight(.semibold)
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(viewModel.monobankToken.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.isLoading)

                        Button(action: {
                            Task { await viewModel.skipMonobankSetup() }
                        }) {
                            Text("Skip for now")
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                        }
                        .disabled(viewModel.isLoading)
                    }
                    .padding(.horizontal, 24)

                    Spacer(minLength: 40)
                }
            }
        }
        .navigationTitle("Monobank")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
    }
}

#Preview {
    MonobankSetupView(viewModel: OnboardingViewModel())
}
