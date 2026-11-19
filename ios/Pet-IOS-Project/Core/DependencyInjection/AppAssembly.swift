// Registers the production implementation for each protocol.
// Call registerServices() once at launch.

import Foundation

class AppAssembly {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    // MARK: - Singleton
    static let shared = AppAssembly()

    private init() {}

    // MARK: - Service Registration

    func registerServices() {
        let container = DIContainer.shared

        container.register(NetworkServiceProtocol.self) { APIClient.shared }
        container.register(StorageServiceProtocol.self) { KeychainManager.shared }

        container.register(AuthServiceProtocol.self) { AuthEndpoint() }
        container.register(AIAdvisorProtocol.self) { AIAdvisorService() }

        container.register(UserRepositoryProtocol.self) { UserRepository() }
        container.register(TransactionRepositoryProtocol.self) { TransactionRepository() }
        container.register(BudgetRepositoryProtocol.self) { BudgetRepository() }
    }
}
