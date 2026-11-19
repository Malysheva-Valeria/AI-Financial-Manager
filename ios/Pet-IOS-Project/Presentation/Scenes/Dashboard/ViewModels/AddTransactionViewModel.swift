// Add transaction view model.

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

    /// One idempotency key per transaction being saved; a new form gets a new key.
    private(set) var idempotencyKey = UUID().uuidString

    /// Changed input gets a fresh key, since the API ignores bodies of repeated keys.
    private var lastAttemptFingerprint: String?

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

    /// Note entered by the user, or nil.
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

        let fingerprint = attemptFingerprint(amount: amountValue)
        if let previous = lastAttemptFingerprint, previous != fingerprint {
            idempotencyKey = UUID().uuidString
        }
        lastAttemptFingerprint = fingerprint

        do {
            let money = Money(amount: amountValue, currency: "UAH")
            _ = try await createTransactionUseCase.execute(
                type: selectedType,
                amount: money,
                source: selectedSource,
                category: selectedCategory.budgetCategory,
                description: noteToSend,
                subcategory: selectedCategory.key,
                transactionDate: transactionDate,
                idempotencyKey: idempotencyKey
            )
            isSaved = true
            notifications.post(name: .transactionsDidChange, object: nil)
        } catch NetworkError.timeout {
            // Timeout: the transaction may already be saved; resaving reuses the key.
            errorMessage = "The server didn't answer in time. The transaction may already be saved. Save again without changes and it won't be duplicated; if you change something, check the list for the earlier entry.".localized
            isLoading = false
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    /// Everything the request carries that the user can change (the day, not the time of day).
    private func attemptFingerprint(amount: Decimal) -> String {
        let day = Calendar.current.dateComponents([.year, .month, .day], from: transactionDate)
        return [selectedType.rawValue, "\(amount)", selectedSource.rawValue, selectedCategory.key,
                noteToSend ?? "", "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"]
            .joined(separator: "|")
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
    /// Posted after the budget or plan changed (income edited on the Budget tab, or the advisor
    /// chat changed income, a bill, a goal or logged cash): screens showing those figures reload.
    static let budgetDidChange = Notification.Name("budgetDidChange")
}
