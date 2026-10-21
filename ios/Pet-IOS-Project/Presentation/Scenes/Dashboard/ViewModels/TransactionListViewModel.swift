//
//  TransactionListViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

enum TransactionFilter: String, CaseIterable {
    case all = "All"
    case expense = "Expense"
    case income = "Income"
}

@MainActor
class TransactionListViewModel: ObservableObject {
    @Published var allTransactions: [Transaction] = []
    @Published var filter: TransactionFilter = .all
    @Published var searchText = ""
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let transactionRepository: TransactionRepositoryProtocol

    init() {
        self.transactionRepository = TransactionRepository()
    }

    init(transactionRepository: TransactionRepositoryProtocol) {
        self.transactionRepository = transactionRepository
    }

    var filtered: [Transaction] {
        let byType: [Transaction]
        switch filter {
        case .all:     byType = allTransactions
        case .expense: byType = allTransactions.filter { $0.type == .expense }
        case .income:  byType = allTransactions.filter { $0.type == .income }
        }
        guard !searchText.isEmpty else { return byType }
        return byType.filter {
            ($0.description ?? "").localizedCaseInsensitiveContains(searchText) ||
            $0.category.displayName.localizedCaseInsensitiveContains(searchText)
        }
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            allTransactions = try await transactionRepository.fetch(startDate: nil, endDate: nil, page: 1, pageSize: 100)
        } catch {
            errorMessage = "Could not load transactions"
        }
        isLoading = false
    }

    /// Saves an edited transaction and swaps it into the list. Returns true on success.
    @discardableResult
    func update(_ transaction: Transaction) async -> Bool {
        do {
            let saved = try await transactionRepository.update(transaction)
            if let index = allTransactions.firstIndex(where: { $0.id == saved.id }) {
                allTransactions[index] = saved
            }
            return true
        } catch {
            errorMessage = "Could not save changes"
            return false
        }
    }

    func delete(at offsets: IndexSet) async {
        let toDelete = offsets.map { filtered[$0] }
        for tx in toDelete {
            do {
                try await transactionRepository.delete(id: tx.id)
                allTransactions.removeAll { $0.id == tx.id }
            } catch {
                errorMessage = "Could not delete transaction"
            }
        }
    }
}
