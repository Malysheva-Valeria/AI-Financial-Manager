import Foundation
import Combine

enum TransactionFilter: String, CaseIterable {
    case all = "All"
    case expense = "Expense"
    case income = "Income"
}

@MainActor
class TransactionListViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var allTransactions: [Transaction] = []
    @Published var filter: TransactionFilter = .all
    @Published var searchText = ""
    @Published var isLoading = false
    /// Set when the first page failed and there is nothing to show: full-screen error + Retry.
    @Published var loadError: String?
    /// Non-blocking errors (delete, load more) shown as an alert.
    @Published var errorMessage: String?
    @Published var isLoadingMore = false
    @Published private(set) var hasMore = false
    /// Transaction waiting for the user to confirm deletion.
    @Published var pendingDelete: Transaction?
    @Published private(set) var deletingIds: Set<String> = []

    static let pageSize = 50
    private var nextPage = 1
    private let transactionRepository: TransactionRepositoryProtocol
    /// Injected so unit tests do not reach the real app's screens: the test host is the app,
    /// and a global post made its Dashboard reload from the live API on every test.
    private let notifications: NotificationCenter

    init() {
        self.transactionRepository = TransactionRepository()
        self.notifications = .default
    }

    init(transactionRepository: TransactionRepositoryProtocol, notifications: NotificationCenter = .default) {
        self.transactionRepository = transactionRepository
        self.notifications = notifications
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
            ($0.subcategoryName ?? "").localizedCaseInsensitiveContains(searchText) ||
            $0.category.displayName.localizedCaseInsensitiveContains(searchText)
        }
    }

    /// First page (also pull-to-refresh).
    func load() async {
        isLoading = allTransactions.isEmpty
        loadError = nil
        defer { isLoading = false }
        do {
            let batch = try await transactionRepository.fetch(startDate: nil, endDate: nil, page: 1, pageSize: Self.pageSize)
            allTransactions = batch
            nextPage = 2
            hasMore = batch.count == Self.pageSize
        } catch {
            let message = error.userMessage(fallback: "Could not load transactions".localized)
            if allTransactions.isEmpty { loadError = message } else { errorMessage = message }
        }
    }

    /// At most this many pages per scroll trigger while looking for rows that match the filter.
    static let maxPagesPerLoadMore = 10

    /// Infinite scroll; keeps paging until a new visible row appears or the list ends.
    func loadMoreIfNeeded(current transaction: Transaction) async {
        guard hasMore, !isLoadingMore, transaction.id == filtered.last?.id else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let shownBefore = filtered.count
        var pagesLoaded = 0
        do {
            repeat {
                let batch = try await transactionRepository.fetch(startDate: nil, endDate: nil, page: nextPage, pageSize: Self.pageSize)
                let known = Set(allTransactions.map(\.id))
                allTransactions += batch.filter { !known.contains($0.id) }   // pages shift if rows were added meanwhile
                nextPage += 1
                pagesLoaded += 1
                hasMore = batch.count == Self.pageSize
            } while hasMore && filtered.count == shownBefore && pagesLoaded < Self.maxPagesPerLoadMore
        } catch {
            errorMessage = error.userMessage(fallback: "Could not load transactions".localized)
        }
    }

    /// Saves an edited transaction and swaps it into the list. Returns nil on success, otherwise
    /// the error text for the edit sheet (an alert on this screen would sit behind the sheet).
    func update(_ transaction: Transaction) async -> String? {
        do {
            let saved = try await transactionRepository.update(transaction)
            if let index = allTransactions.firstIndex(where: { $0.id == saved.id }) {
                allTransactions[index] = saved
            }
            notifications.post(name: .transactionsDidChange, object: nil)
            return nil
        } catch {
            return error.userMessage(fallback: "Could not save changes".localized)
        }
    }

    /// Swipe / Edit-mode delete only asks; `confirmDelete(_:)` performs it.
    func requestDelete(at offsets: IndexSet) {
        guard let index = offsets.first, filtered.indices.contains(index) else { return }
        pendingDelete = filtered[index]
    }

    func confirmDelete(_ tx: Transaction) async {
        pendingDelete = nil
        await delete(tx)
    }

    /// Optimistic: the row disappears at once and comes back if the API refuses.
    func delete(_ tx: Transaction) async {
        guard !deletingIds.contains(tx.id),
              let index = allTransactions.firstIndex(where: { $0.id == tx.id }) else { return }
        deletingIds.insert(tx.id)
        allTransactions.remove(at: index)
        defer { deletingIds.remove(tx.id) }
        do {
            try await transactionRepository.delete(id: tx.id)
            notifications.post(name: .transactionsDidChange, object: nil)
        } catch {
            allTransactions.insert(tx, at: min(index, allTransactions.count))
            errorMessage = error.userMessage(fallback: "Could not delete transaction".localized)
        }
    }
}
