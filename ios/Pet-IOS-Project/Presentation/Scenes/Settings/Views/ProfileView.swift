//
//  ProfileView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct ProfileView: View {
    @State private var profile: UserProfile?
    @State private var isLoading = true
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

            if isLoading {
                ProgressView().tint(Color(hex: "#D0D0D0"))
            } else if let profile {
                ScrollView {
                    VStack(spacing: 28) {
                        // Avatar
                        ZStack {
                            Circle()
                                .fill(Color(hex: "#303030"))
                                .frame(width: 88, height: 88)
                            Text(String(profile.email.prefix(1)).uppercased())
                                .font(.system(size: 36, weight: .semibold))
                                .foregroundColor(Color(hex: "#D0D0D0"))
                        }
                        .padding(.top, 32)

                        // Info rows
                        VStack(spacing: 0) {
                            ProfileRow(label: "Email", value: profile.email)
                            Divider().background(Color(hex: "#383838"))
                            ProfileRow(label: "Mode", value: profile.trackingMode.displayName)
                            Divider().background(Color(hex: "#383838"))
                            ProfileRow(label: "Member since", value: profile.createdAt.formatted(date: .long, time: .omitted))
                        }
                        .background(Color(hex: "#181818"))
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color(hex: "#383838"), lineWidth: 1)
                        )
                        .padding(.horizontal)
                    }
                    .padding(.bottom, 40)
                }
            }
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color(hex: "#181818"), for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task {
            profile = try? await userRepository.getCurrentUser()
            isLoading = false
        }
    }
}

private struct ProfileRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundColor(Color(hex: "#A8A8A8"))
            Spacer()
            Text(value)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

#Preview {
    NavigationStack { ProfileView() }
}
