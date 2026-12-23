// Settings screen.

import SwiftUI

struct SettingsView: View {
    @StateObject private var viewModel = SettingsViewModel()
    @EnvironmentObject var coordinator: AppCoordinator
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            ZStack {
                BurgundyGlowBackground()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Profile Section
                        VStack(spacing: 12) {
                            Image(systemName: "person.circle.fill")
                                .font(.system(size: 64))
                                .foregroundColor(.appAccent)
                            
                            Text(viewModel.userEmail)
                                .font(.headline)
                                .foregroundColor(.appTextPrimary)
                        }
                        .padding(.top, 24)
                        
                        if let profileError = viewModel.profileError {
                            InlineErrorBanner(message: profileError) { await viewModel.loadProfile() }
                                .padding(.horizontal)
                        }

                        // Tracking Mode
                        SettingsSection(title: "Tracking") {
                            VStack(spacing: 16) {
                                Picker("Mode", selection: $viewModel.trackingMode) {
                                    Text("Manual").tag(TrackingMode.manual)
                                    Text("Auto (Monobank)").tag(TrackingMode.autoMono)
                                }
                                .pickerStyle(.segmented)
                                .colorScheme(.dark)
                                
                                if viewModel.isMonobankConnected {
                                    Label("Monobank connected".localized, systemImage: "checkmark.seal.fill")
                                        .font(.footnote)
                                        .foregroundColor(.appTextSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if viewModel.trackingMode == .manual {
                                        Text("Saving in manual mode disconnects Monobank.".localized)
                                            .font(.caption)
                                            .foregroundColor(.appTextSecondary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }

                                if viewModel.trackingMode == .autoMono {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(viewModel.isMonobankConnected
                                             ? "New Monobank token (optional)".localized
                                             : "Monobank Token".localized)
                                            .font(.subheadline)
                                            .foregroundColor(.appTextSecondary)

                                        // SecureField: the token gives read access to the bank account.
                                        SecureField("Enter token", text: $viewModel.monobankToken)
                                            .textFieldStyle(DarkTextFieldStyle())
                                            .textInputAutocapitalization(.never)
                                            .autocorrectionDisabled()
                                            .textContentType(.password)
                                    }
                                }
                            }
                        }
                        
                        SettingsSection(title: "Income") {
                            Picker("How money comes in".localized, selection: Binding(
                                get: { viewModel.incomeMode },
                                set: { mode in Task { await viewModel.setIncomeMode(mode) } }
                            )) {
                                ForEach(IncomeMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .disabled(!viewModel.profileLoaded || viewModel.isSavingIncomeMode)
                            .accessibilityLabel("How money comes in".localized)
                            Text(viewModel.incomeMode == .irregular
                                 ? "The plan uses the money you actually received and stretches it until the next expected payment.".localized
                                 : "The plan uses your monthly income from the budget.".localized)
                                .font(.caption)
                                .foregroundColor(.appTextSecondary)
                            if let error = viewModel.incomeModeError {
                                Text(error)
                                    .font(.caption)
                                    .foregroundColor(.appError)
                            }
                        }

                        // Advisor tone
                        SettingsSection(title: "Advisor") {
                            Picker("Advisor tone".localized, selection: Binding(
                                get: { viewModel.advisorTone },
                                set: { tone in Task { await viewModel.setAdvisorTone(tone) } }
                            )) {
                                ForEach(AdvisorTone.allCases) { tone in
                                    Text(tone.title).tag(tone)
                                }
                            }
                            .pickerStyle(.segmented)
                            .disabled(!viewModel.profileLoaded || viewModel.isSavingTone)
                            .accessibilityLabel("Advisor tone".localized)
                            Text("How the advisor talks to you. Verdicts and numbers stay the same.".localized)
                                .font(.caption)
                                .foregroundColor(.appTextSecondary)
                            if let toneError = viewModel.toneError {
                                Text(toneError)
                                    .font(.caption)
                                    .foregroundColor(.appError)
                            }
                        }

                        SettingsSection(title: "Notifications") {
                            Toggle("Cash Reminder", isOn: Binding(
                                get: { viewModel.cashReminder },
                                set: { newValue in Task { await viewModel.setCashReminder(newValue) } }
                            ))
                                .tint(.appAccent)
                                .foregroundColor(.appTextPrimary)
                                .disabled(viewModel.isSavingReminder)
                            Text("Every day at 21:00 while you track manually.".localized)
                                .font(.caption)
                                .foregroundColor(.appTextSecondary)
                            if let reminderError = viewModel.reminderError {
                                Text(reminderError)
                                    .font(.caption)
                                    .foregroundColor(.appError)
                            }
                        }

                        // Security
                        if viewModel.canUseBiometrics {
                            SettingsSection(title: "Security") {
                                Toggle(String(format: "unlock_with_format".localized, viewModel.biometryName), isOn: Binding(
                                    get: { viewModel.biometricLockEnabled },
                                    set: { on in Task { await viewModel.setBiometricLock(on) } }
                                ))
                                    .tint(.appAccent)
                                    .foregroundColor(.appTextPrimary)
                                    .disabled(viewModel.isCheckingBiometrics)
                                if let error = viewModel.biometricError {
                                    Text(error)
                                        .font(.caption)
                                        .foregroundColor(.appError)
                                }
                            }
                        }
                        
                        // Save error
                        if let saveError = viewModel.saveError {
                            Text(saveError)
                                .font(.caption)
                                .foregroundColor(.appError)
                                .padding(.horizontal)
                        }

                        if viewModel.saveSucceeded {
                            Label("Saved".localized, systemImage: "checkmark.circle.fill")
                                .font(.footnote)
                                .foregroundColor(.appTextSecondary)
                        }

                        // Save Button
                        Button(action: {
                            viewModel.saveSettings()
                        }) {
                            if viewModel.isLoading {
                                ProgressView().tint(.appOnAccent)
                            } else {
                                Text("Save Settings").fontWeight(.semibold)
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.horizontal)
                        .disabled(viewModel.isLoading || !viewModel.profileLoaded || !viewModel.hasChanges)
                        
                        // Logout Button
                        Button(action: {
                            Task {
                                await viewModel.logout()
                            }
                        }) {
                            if viewModel.isLoggingOut {
                                ProgressView()
                                    .tint(.appError)
                            } else {
                                HStack {
                                    Image(systemName: "arrow.right.square")
                                    Text("Logout")
                                        .fontWeight(.semibold)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.appSurface)
                        .foregroundColor(.appError)
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.appError.opacity(0.3), lineWidth: 1)
                        )
                        .padding(.horizontal)
                        .disabled(viewModel.isLoggingOut)

                        // Delete account error
                        if let deleteError = viewModel.deleteError {
                            Text(deleteError)
                                .font(.caption)
                                .foregroundColor(.appError)
                                .padding(.horizontal)
                        }

                        // Delete Account Button
                        Button(role: .destructive, action: {
                            showDeleteConfirmation = true
                        }) {
                            if viewModel.isDeletingAccount {
                                ProgressView()
                                    .tint(.appError)
                            } else {
                                Text("Delete Account")
                                    .fontWeight(.semibold)
                                    .foregroundColor(.appError)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal)
                        .disabled(viewModel.isLoading || viewModel.isDeletingAccount)

                        Spacer(minLength: 40)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .alert("Delete Account", isPresented: $showDeleteConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    Task { await viewModel.deleteAccount() }
                }
            } message: {
                Text("This permanently deletes your account and all your transactions and budgets. This cannot be undone.")
            }
        }
        .task { await viewModel.loadProfile() }
        .onChange(of: viewModel.isLoggedOut) { _, isLoggedOut in
            if isLoggedOut {
                coordinator.didLogout()
            }
        }
    }
}

// MARK: - Settings Section

struct SettingsSection<Content: View>: View {
    let title: String
    let content: Content
    
    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.localized)
                .font(.headline)
                .foregroundColor(.appTextPrimary)
                .padding(.horizontal)
            
            VStack(spacing: 0) {
                content
                    .padding()
            }
            .background(Color.appSurface)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.appBorder, lineWidth: 1)
            )
            .padding(.horizontal)
        }
    }
}

#Preview {
    SettingsView()
}