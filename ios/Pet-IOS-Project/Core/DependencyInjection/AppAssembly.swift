//
//  AppAssembly.swift
//  Pet-IOS-Project
//
//  Registers the concrete implementation each protocol resolves to.
//  Call registerServices() once at app launch (see Pet_IOS_ProjectApp.init).
//
//  Most UseCases/ViewModels take their dependency as a protocol-typed init
//  parameter defaulting to the concrete type directly (compile-time,
//  type-safe injection — easy to override in tests/previews without
//  touching this container at all). DIContainer exists for the cases that
//  want to resolve a dependency dynamically instead, and to have one place
//  that documents which concrete type is "the" production implementation
//  of each protocol.
//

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
