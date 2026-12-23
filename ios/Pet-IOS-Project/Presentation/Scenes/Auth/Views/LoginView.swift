import SwiftUI

struct LoginView: View {
    @StateObject private var viewModel = LoginViewModel()
    @EnvironmentObject var coordinator: AppCoordinator
    @EnvironmentObject var router: NavigationRouter
    /// Return moves to the next field and submits from the last one: with the keyboard up the
    /// Login button sits under it.
    private enum Field { case email, password }
    @FocusState private var focused: Field?

    var body: some View {
        ZStack {
            BurgundyGlowBackground()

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

                    if let notice = coordinator.sessionNotice {
                        Label(notice, systemImage: "clock.badge.exclamationmark")
                            .font(.footnote)
                            .foregroundColor(.appTextPrimary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.appSurface)
                            .cornerRadius(10)
                            .padding(.horizontal, 32)
                    }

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
                                .textContentType(.password)
                                .submitLabel(.go)
                                .focused($focused, equals: .password)
                                .onSubmit {
                                    guard viewModel.isFormValid, !viewModel.isLoading else { return }
                                    Task { await viewModel.login() }
                                }
                        }

                        if let error = viewModel.errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.appError)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Button("Forgot password?") {
                            router.goToForgotPassword(email: viewModel.email.trimmingCharacters(in: .whitespaces))
                        }
                        .font(.footnote)
                        .foregroundColor(.appAccent)
                        .frame(maxWidth: .infinity, alignment: .trailing)

                        Button(action: {
                            Task { await viewModel.login() }
                        }) {
                            if viewModel.isLoading {
                                ProgressView().tint(.appOnAccent)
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
                // On iPad the form stretched across the whole screen; keep a readable width.
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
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
