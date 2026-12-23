// NavigationPath for the auth flow.

import Foundation
import Combine
import SwiftUI

enum AuthRoute: Hashable {
    case register
    case forgotPassword(email: String)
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

    func goToForgotPassword(email: String) {
        authPath.append(AuthRoute.forgotPassword(email: email))
    }

    func goBack() {
        if !authPath.isEmpty {
            authPath.removeLast()
        }
    }
}
