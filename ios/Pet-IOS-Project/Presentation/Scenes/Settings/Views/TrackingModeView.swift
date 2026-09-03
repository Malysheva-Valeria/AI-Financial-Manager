//
//  TrackingModeView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct TrackingModeView: View {
    @State private var selectedMode: TrackingMode = .manual
    @State private var monobankToken = ""
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var didSave = false
    @Environment(\.dismiss) private var dismiss
    private let userRepository: UserRepositoryProtocol

    init() {
        self.userRepository = UserRepository()
    }

    init(userRepository: UserRepositoryProtocol) {
        self.userRepository = userRepository
    }

    var body: some View {
        ZStack {
            Color(hex: "#000000").ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    // Mode options
                    VStack(spacing: 12) {
                        ForEach(TrackingMode.allCases, id: \.self) { mode in
                            ModeOptionRow(
                                mode: mode,
                                isSelected: selectedMode == mode,
                                onTap: { selectedMode = mode }
                            )
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 16)

                    // Monobank token input
                    if selectedMode == .autoMono {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Monobank Token")
                                .font(.subheadline)
                                .foregroundColor(Color(hex: "#A8A8A8"))
                                .padding(.horizontal)

                            TextField("Paste your token here", text: $monobankToken)
                                .font(.system(.body, design: .monospaced))
                                .foregroundColor(.white)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .padding()
                                .background(Color(hex: "#181818"))
                                .cornerRadius(10)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color(hex: "#383838"), lineWidth: 1)
                                )
                                .padding(.horizontal)
                        }
                    }

                    if let error = saveError {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(Color(hex: "#FF6B6B"))
                            .padding(.horizontal)
                    }

                    // Save button
                    Button(action: save) {
                        if isSaving {
                            ProgressView().tint(.black)
                        } else {
                            Text("Save")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color(hex: "#D0D0D0"))
                    .foregroundColor(.black)
                    .cornerRadius(12)
                    .padding(.horizontal)
                    .disabled(isSaving)
                }
                .padding(.bottom, 40)
            }
        }
        .navigationTitle("Tracking Mode")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color(hex: "#181818"), for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onChange(of: didSave) { _, saved in
            if saved { dismiss() }
        }
    }

    private func save() {
        isSaving = true
        saveError = nil
        Task {
            do {
                try await userRepository.updateSettings(
                    trackingMode: selectedMode,
                    monobankToken: selectedMode == .autoMono && !monobankToken.isEmpty ? monobankToken : nil
                )
                didSave = true
            } catch {
                saveError = error.localizedDescription
            }
            isSaving = false
        }
    }
}

private struct ModeOptionRow: View {
    let mode: TrackingMode
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 16) {
                Image(systemName: mode.iconName)
                    .font(.title3)
                    .foregroundColor(isSelected ? .black : Color(hex: "#D0D0D0"))
                    .frame(width: 36)

                VStack(alignment: .leading, spacing: 4) {
                    Text(mode.displayName)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(isSelected ? .black : .white)
                    Text(mode.description)
                        .font(.caption)
                        .foregroundColor(isSelected ? Color(hex: "#505050") : Color(hex: "#707070"))
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundColor(.black)
                        .fontWeight(.semibold)
                }
            }
            .padding(16)
            .background(isSelected ? Color(hex: "#D0D0D0") : Color(hex: "#181818"))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.clear : Color(hex: "#383838"), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack { TrackingModeView() }
}
