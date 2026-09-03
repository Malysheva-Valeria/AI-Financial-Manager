//
//  LoginView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct LoginView: View {
    @StateObject private var viewModel = LoginViewModel()
    @EnvironmentObject var coordinator: AppCoordinator
    @EnvironmentObject var router: NavigationRouter

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 32) {
                    // Logo
                    VStack(spacing: 8) {
                        Image(systemName: "chart.pie.fill")
                            .font(.system(size: 64))
                            .foregroundColor(.appAccent)
                        Text("Finance Manager")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.appTextPrimary)
                        Text("Track smarter, spend better")
                            .font(.subheadline)
                            .foregroundColor(.appTextSecondary)
                    }
                    .padding(.top, 60)

                    // Form
                    VStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Email")
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                            TextField("", text: $viewModel.email)
                                .textFieldStyle(DarkTextFieldStyle())
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Password")
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                            SecureField("", text: $viewModel.password)
                                .textFieldStyle(DarkTextFieldStyle())
                        }

                        if let error = viewModel.errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.appError)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Button(action: {
                            Task { await viewModel.login() }
                        }) {
                            if viewModel.isLoading {
                                ProgressView().tint(.appBackground)
                            } else {
                                Text("Login").fontWeight(.semibold)
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!viewModel.isFormValid || viewModel.isLoading)
                    }
                    .padding(24)
                    .background(Color.appSurface)
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.appBorder, lineWidth: 1)
                    )
                    .padding(.horizontal, 32)

                    // Sign Up link
                    Button(action: { router.goToRegister() }) {
                        HStack(spacing: 4) {
                            Text("Don't have an account?")
                                .foregroundColor(.appTextSecondary)
                            Text("Sign Up")
                                .foregroundColor(.appAccent)
                                .fontWeight(.semibold)
                        }
                        .font(.subheadline)
                    }

                    Spacer(minLength: 40)
                }
            }
        }
        .navigationBarHidden(true)
        .onChange(of: viewModel.isLoggedIn) { _, isLoggedIn in
            if isLoggedIn {
                coordinator.didLogin()
            }
        }
    }
}

#Preview {
    LoginView()
        .environmentObject(AppCoordinator())
        .environmentObject(NavigationRouter())
}
