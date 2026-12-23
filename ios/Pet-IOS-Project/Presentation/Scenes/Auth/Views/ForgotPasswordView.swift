import SwiftUI

struct ForgotPasswordView: View {
    @StateObject private var viewModel: ForgotPasswordViewModel
    @EnvironmentObject var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss
    private enum Field { case email, code, password, confirm }
    @FocusState private var focused: Field?

    init(email: String = "") {
        _viewModel = StateObject(wrappedValue: ForgotPasswordViewModel(email: email))
    }

    var body: some View {
        ZStack {
            BurgundyGlowBackground()

            ScrollView {
                VStack(spacing: 32) {
                    VStack(spacing: 8) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 56))
                            .foregroundColor(.appAccent)
                        Text("Reset Password")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.appTextPrimary)
                        Text(viewModel.step == .email
                             ? "Enter your email and we'll send you a code"
                             : "Enter the code from the email and a new password")
                            .font(.subheadline)
                            .foregroundColor(.appTextSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 40)
                    .padding(.horizontal, 32)

                    VStack(spacing: 20) {
                        field("Email") {
                            TextField("", text: $viewModel.email)
                                .textFieldStyle(DarkTextFieldStyle())
                                .keyboardType(.emailAddress)
                                .textContentType(.username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .disabled(viewModel.step == .code)
                                .focused($focused, equals: .email)
                                .submitLabel(.send)
                                .onSubmit { Task { await viewModel.sendCode() } }
                        }

                        if viewModel.step == .code {
                            field("Code") {
                                TextField("", text: $viewModel.code)
                                    .textFieldStyle(DarkTextFieldStyle())
                                    .keyboardType(.numberPad)
                                    .textContentType(.oneTimeCode)
                                    .focused($focused, equals: .code)
                                    .onChange(of: viewModel.code) { _, value in
                                        let digits = String(value.filter(\.isNumber).prefix(6))
                                        if digits != value { viewModel.code = digits }
                                    }
                            }
                            field("New Password") {
                                SecureField("", text: $viewModel.newPassword)
                                    .textFieldStyle(DarkTextFieldStyle())
                                    .textContentType(.newPassword)
                                    .focused($focused, equals: .password)
                                    .submitLabel(.next)
                                    .onSubmit { focused = .confirm }
                            }
                            field("Confirm Password") {
                                SecureField("", text: $viewModel.confirmPassword)
                                    .textFieldStyle(DarkTextFieldStyle())
                                    .textContentType(.newPassword)
                                    .focused($focused, equals: .confirm)
                                    .submitLabel(.go)
                                    .onSubmit { Task { await viewModel.resetPassword() } }
                            }
                            if let error = viewModel.passwordError {
                                message(error, color: .appError)
                            }
                        }

                        if let info = viewModel.infoMessage {
                            message(info, color: .appTextSecondary)
                        }
                        if let error = viewModel.errorMessage {
                            message(error, color: .appError)
                        }

                        Button(action: {
                            Task {
                                if viewModel.step == .email {
                                    await viewModel.sendCode()
                                    if viewModel.step == .code { focused = .code }
                                } else {
                                    await viewModel.resetPassword()
                                }
                            }
                        }) {
                            if viewModel.isLoading {
                                ProgressView().tint(.appOnAccent)
                            } else {
                                Text(viewModel.step == .email ? "Send Code" : "Change Password")
                                    .fontWeight(.semibold)
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(viewModel.step == .email ? !viewModel.canSendCode : !viewModel.canReset)

                        if viewModel.step == .code {
                            Button("Send a new code") { viewModel.startOver() }
                                .font(.footnote)
                                .foregroundColor(.appAccent)
                        }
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
                        Text("Back to Login")
                            .foregroundColor(.appAccent)
                            .fontWeight(.semibold)
                            .font(.subheadline)
                    }

                    Spacer(minLength: 40)
                }
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: viewModel.isLoggedIn) { _, isLoggedIn in
            if isLoggedIn {
                coordinator.didLogin()
            }
        }
    }

    private func field<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline)
                .foregroundColor(.appTextSecondary)
            content()
        }
    }

    private func message(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption)
            .foregroundColor(color)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    ForgotPasswordView(email: "user@example.com")
        .environmentObject(AppCoordinator())
}
