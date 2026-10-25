//
//  RegisterView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct RegisterView: View {
    @StateObject private var viewModel = RegisterViewModel()
    @EnvironmentObject var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss
    /// Return walks through the fields and submits from the last one (the button is under the keyboard).
    private enum Field { case email, password, confirm }
    @FocusState private var focused: Field?

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 32) {
                    // Logo
                    VStack(spacing: 8) {
                        Image(systemName: "person.badge.plus.fill")
                            .font(.system(size: 56))
                            .foregroundColor(.appAccent)
                        Text("Create Account")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.appTextPrimary)
                    }
                    .padding(.top, 40)

                    // Form
                    VStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Email")
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                            TextField("", text: $viewModel.email)
                                .textFieldStyle(DarkTextFieldStyle())
                                .keyboardType(.emailAddress)
                                .textContentType(.username)
                                .submitLabel(.next)
                                .focused($focused, equals: .email)
                                .onSubmit { focused = .password }
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Password")
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                            SecureField("", text: $viewModel.password)
                                .textFieldStyle(DarkTextFieldStyle())
                                .textContentType(.newPassword)
                                .submitLabel(.next)
                                .focused($focused, equals: .password)
                                .onSubmit { focused = .confirm }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Confirm Password")
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                            SecureField("", text: $viewModel.confirmPassword)
                                .textFieldStyle(DarkTextFieldStyle())
                                .textContentType(.newPassword)
                                .submitLabel(.join)
                                .focused($focused, equals: .confirm)
                                .onSubmit {
                                    guard viewModel.isFormValid, !viewModel.isLoading else { return }
                                    Task { await viewModel.register() }
                                }
                            if let error = viewModel.passwordError {
                                Text(error)
                                    .font(.caption)
                                    .foregroundColor(.appError)
                            }
                        }

                        if let error = viewModel.errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.appError)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Button(action: {
                            Task { await viewModel.register() }
                        }) {
                            if viewModel.isLoading {
                                ProgressView().tint(.appBackground)
                            } else {
                                Text("Sign Up").fontWeight(.semibold)
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!viewModel.isFormValid || viewModel.isLoading)
                        .padding(.top, 8)
                    }
                    .padding(24)
                    .background(Color.appSurface)
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.appBorder, lineWidth: 1)
                    )
                    .padding(.horizontal, 32)

                    Button(action: { dismiss() }) {
                        HStack(spacing: 4) {
                            Text("Already have an account?")
                                .foregroundColor(.appTextSecondary)
                            Text("Login")
                                .foregroundColor(.appAccent)
                                .fontWeight(.semibold)
                        }
                        .font(.subheadline)
                    }

                    Spacer(minLength: 40)
                }
                // On iPad the form stretched across the whole screen; keep a readable width.
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: viewModel.isRegistered) { _, isRegistered in
            if isRegistered {
                coordinator.didRegister()
            }
        }
    }
}

#Preview {
    RegisterView()
        .environmentObject(AppCoordinator())
}
