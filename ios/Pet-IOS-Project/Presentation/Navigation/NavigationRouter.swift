//
//  NavigationRouter.swift
//  Pet-IOS-Project
//
//  Manages the NavigationPath for the auth flow.
//  Injected as @EnvironmentObject into auth screens.
//

import Foundation
import Combine
import SwiftUI

enum AuthRoute: Hashable {
    case register
}

@MainActor
final class NavigationRouter: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var authPath = NavigationPath()

    func goToRegister() {
        authPath.append(AuthRoute.register)
    }

    func goBack() {
        if !authPath.isEmpty {
            authPath.removeLast()
        }
    }
}
