//
//  OnboardingView.swift
//  Pet-IOS-Project
//
//  Container that shows onboarding steps after registration.
//  Steps: ModeSelection → (optional) MonobankSetup
//

import SwiftUI

struct OnboardingView: View {
    @StateObject private var viewModel = OnboardingViewModel()
    @EnvironmentObject var coordinator: AppCoordinator

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.currentStep {
                case .modeSelection:
                    ModeSelectionView(viewModel: viewModel)
                case .monobankSetup:
                    MonobankSetupView(viewModel: viewModel)
                }
            }
        }
        .onChange(of: viewModel.isComplete) { _, isComplete in
            if isComplete {
                coordinator.didCompleteOnboarding()
            }
        }
    }
}

#Preview {
    OnboardingView()
        .environmentObject(AppCoordinator())
}
