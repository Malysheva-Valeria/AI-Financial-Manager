//
//  AddTransactionViewModel.swift
//  Pet-IOS-Project
//
//  ViewModel for Add Transaction Screen
//

import Foundation
import Combine

@MainActor
class AddTransactionViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    // MARK: - Published Properties
    
    @Published var amount: String = ""
    @Published var selectedType: TransactionType = .expense
    @Published var selectedCategory: Category = .groceries
    @Published var selectedSource: TransactionSource = .cashManual
    @Published var description: String = ""
    @Published var transactionDate: Date
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var isSaved: Bool = false
    
    // MARK: - Use Case

    private let createTransactionUseCase: CreateTransactionUseCase

    /// One key per open form: every attempt to save this transaction (button again, retry after a
    /// timeout or lost connection, the client's automatic retry) sends it, so the API stores it
    /// once. A new form gets a new key. 36 characters of [0-9A-F-], within the API's 8–64 rule.
    let idempotencyKey = UUID().uuidString

    /// Injected for tests (see TransactionListViewModel.notifications).
    private let notifications: NotificationCenter

    init(transactionRepository: TransactionRepositoryProtocol = TransactionRepository(),
         notifications: NotificationCenter = .default,
         now: Date = Date()) {
        self.notifications = notifications
        self.createTransactionUseCase = CreateTransactionUseCase(transactionRepository: transactionRepository)
        self.latestAllowedDate = Transaction.latestAllowedDate(now: now)
        self.transactionDate = min(now, latestAllowedDate)
    }

    /// The API's "today" is the Kyiv date; the picker stops there (see `Transaction.latestAllowedDate`).
    let latestAllowedDate: Date

    // MARK: - Computed Properties

    var availableCategories: [Category] {
        Category.systemCategories.filter { category in
            switch selectedType {
            case .income:
                return category.budgetCategory == .savings
            case .expense:
                return true
            }
        }
    }

    /// Accepts both "350.50" and "350,50" (the Ukrainian decimal pad types a comma).
    /// Without this, Decimal(string: "350,50") silently became 350.
    var parsedAmount: Decimal? {
        Money.parseUserAmount(amount)
    }

    /// What the user typed, or nil. The category name is no longer written into the note: the API
    /// accepts an empty one now, and lists show the category when there is no note.
    var noteToSend: String? {
        let note = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? nil : note
    }

    var isFormValid: Bool {
        parsedAmount != nil
    }

    // MARK: - Actions

    func saveTransaction() async {
        guard !isLoading else { return }
        guard isFormValid else {
            errorMessage = "Please enter valid amount".localized
            return
        }

        guard let amountValue = parsedAmount else { return }
        guard amountValue <= Money.maxTransactionAmount else {
            // Caught here so the user gets a clear message instead of the API's raw 422 text.
            errorMessage = "Amount is too large".localized
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            let money = Money(amount: amountValue, currency: "UAH")
            _ = try await createTransactionUseCase.execute(
                type: selectedType,
                amount: money,
                source: selectedSource,
                category: selectedCategory.budgetCategory,
                description: noteToSend,
                transactionDate: transactionDate,
                idempotencyKey: idempotencyKey
            )
            isSaved = true
            notifications.post(name: .transactionsDidChange, object: nil)
        } catch NetworkError.timeout {
            // The request may have been stored and only the answer lost. Saving again sends the
            // same key, so the API returns that record instead of creating a second one.
            errorMessage = "The server didn't answer in time. The transaction may already be saved — save again, it won't be duplicated.".localized
            isLoading = false
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    func updateType(_ type: TransactionType) {
        selectedType = type
        // Auto-select first available category
        if let firstCategory = availableCategories.first {
            selectedCategory = firstCategory
        }
    }
}

extension Notification.Name {
    /// Posted after a transaction is created, edited or deleted, so screens that
    /// loaded their data once (Dashboard, Budget) can reload it.
    static let transactionsDidChange = Notification.Name("transactionsDidChange")
}
