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

    private let endpoint = TransactionEndpoint()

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
            let response = try await endpoint.getTransactions(pageSize: 100)
            allTransactions = response.items.compactMap { $0.toDomain() }
        } catch {
            errorMessage = "Could not load transactions"
        }
        isLoading = false
    }

    func delete(at offsets: IndexSet) async {
        let toDelete = offsets.map { filtered[$0] }
        for tx in toDelete {
            do {
                try await endpoint.deleteTransaction(id: tx.id)
                allTransactions.removeAll { $0.id == tx.id }
            } catch {
                errorMessage = "Could not delete transaction"
            }
        }
    }
}
