import Foundation
import Combine

@MainActor
class BudgetViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var budget: Budget?
    @Published var transactions: [Transaction] = []
    @Published var hasBudget = false
    @Published var isLoading = false
    /// Non-blocking problem shown as a banner above the overview (e.g. spending failed to load).
    @Published var errorMessage: String?
    /// Budget failed to load (not a 404).
    @Published var loadError: String?

    // Setup form
    @Published var incomeText = ""
    @Published var isCreating = false
    @Published var createError: String?

    // Edit income sheet
    @Published var incomeEditText = ""
    @Published private(set) var isSavingIncome = false
    @Published var incomeEditError: String?

    private let budgetRepository: BudgetRepositoryProtocol
    private let fetchTransactionsUseCase: FetchTransactionsUseCase
    private let notifications: NotificationCenter

    init() {
        self.budgetRepository = BudgetRepository()
        self.fetchTransactionsUseCase = FetchTransactionsUseCase()
        self.notifications = .default
    }

    init(
        budgetRepository: BudgetRepositoryProtocol,
        fetchTransactionsUseCase: FetchTransactionsUseCase,
        notifications: NotificationCenter = .default
    ) {
        self.budgetRepository = budgetRepository
        self.fetchTransactionsUseCase = fetchTransactionsUseCase
        self.notifications = notifications
    }

    // MARK: - Edit monthly income

    /// Fills the sheet with the current income as plain digits ("17000" / "17000,5"), which the
    /// decimal pad can edit without fighting thousands separators.
    func beginIncomeEdit() {
        incomeEditError = nil
        guard let income = budget?.monthlyIncome.amount else { incomeEditText = ""; return }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        f.locale = .current
        incomeEditText = f.string(from: income as NSDecimalNumber) ?? "\(income)"
    }

    /// Positive, at most 2 decimals, within the API's limit; nil otherwise.
    var parsedIncomeEdit: Decimal? {
        guard let value = Money.parseUserAmount(incomeEditText), value <= Money.maxTransactionAmount else { return nil }
        return value
    }

    /// Something valid and different from what is stored.
    var canSaveIncome: Bool {
        guard !isSavingIncome, let value = parsedIncomeEdit, let current = budget?.monthlyIncome.amount else { return false }
        return value != current
    }

    /// Hint under the field while the text cannot be saved (empty text says nothing).
    var incomeEditHint: String? {
        let text = incomeEditText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, parsedIncomeEdit == nil else { return nil }
        if let value = Decimal(string: text.replacingOccurrences(of: ",", with: ".")), value > Money.maxTransactionAmount {
            return "Income is too large".localized
        }
        return "Enter a positive amount with up to 2 decimals".localized
    }

    /// True when the limits are the standard 50/30/20 of the income (1 ₴ slack). The server keeps
    /// the standard split standard when only the income changes, and keeps the shares of a custom one.
    var hasStandardSplit: Bool {
        guard let budget else { return true }
        let income = budget.monthlyIncome.amount
        func near(_ a: Decimal, _ b: Decimal) -> Bool { abs(a - b) <= Self.limitsTolerance }
        return near(budget.allocatedNeeds.amount, income * Decimal(string: "0.5")!)
            && near(budget.allocatedWants.amount, income * Decimal(string: "0.3")!)
            && near(budget.allocatedSavings.amount, income * Decimal(string: "0.2")!)
    }

    /// The note under the income field: what happens to the category limits.
    var incomeSplitNote: String {
        hasStandardSplit
            ? "The 50/30/20 split is recalculated automatically.".localized
            : "Your limits keep their current shares of the income.".localized
    }

    /// PATCH the income; on success dependent screens reload.
    /// Returns true when the sheet can close.
    @discardableResult
    func saveIncome() async -> Bool {
        guard canSaveIncome, let value = parsedIncomeEdit, let current = budget else { return false }
        isSavingIncome = true
        incomeEditError = nil
        defer { isSavingIncome = false }
        do {
            budget = try await budgetRepository.updateIncome(
                budgetId: current.id,
                monthlyIncome: Money(amount: value, currency: current.monthlyIncome.currency))
            notifications.post(name: .budgetDidChange, object: nil)
            return true
        } catch NetworkError.httpError(422, let detail) {
            budget = current
            incomeEditError = Self.incomeValidationMessage(detail)
            return false
        } catch {
            budget = current
            incomeEditError = error.userMessage(fallback: "Couldn't save the income. Please try again.".localized)
            return false
        }
    }

    // MARK: - Edit category limits

    @Published var needsLimitText = ""
    @Published var wantsLimitText = ""
    @Published var savingsLimitText = ""
    @Published private(set) var isSavingLimits = false
    @Published var limitsError: String?

    /// Within this of the income the split counts as complete (the API accepts the same slack).
    static let limitsTolerance: Decimal = 1

    enum LimitsBalance: Equatable {
        case balanced
        case leftToAllocate(Decimal)
        case over(Decimal)
        /// A field is empty, negative, not a number or has more than 2 decimals.
        case invalid
    }

    func beginLimitsEdit() {
        limitsError = nil
        guard let budget else { return }
        needsLimitText = Self.plain(budget.allocatedNeeds.amount)
        wantsLimitText = Self.plain(budget.allocatedWants.amount)
        savingsLimitText = Self.plain(budget.allocatedSavings.amount)
    }

    /// "Reset to 50/30/20" of the current income; needs takes the rounding cent so the sum is exact.
    func resetLimitsToStandard() {
        guard let income = budget?.monthlyIncome.amount else { return }
        let wants = Self.round2(income * Decimal(string: "0.3")!)
        let savings = Self.round2(income * Decimal(string: "0.2")!)
        needsLimitText = Self.plain(income - wants - savings)
        wantsLimitText = Self.plain(wants)
        savingsLimitText = Self.plain(savings)
        limitsError = nil
    }

    /// A limit may be 0 (unlike an income or a purchase), never negative, at most 2 decimals.
    static func parseLimit(_ text: String) -> Decimal? {
        if let value = Money.parseUserAmount(text) { return value }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.range(of: #"^0+([.,]0{1,2})?$"#, options: .regularExpression) != nil ? 0 : nil
    }

    var parsedLimits: (needs: Decimal, wants: Decimal, savings: Decimal)? {
        guard let n = Self.parseLimit(needsLimitText), let w = Self.parseLimit(wantsLimitText),
              let s = Self.parseLimit(savingsLimitText),
              [n, w, s].allSatisfy({ $0 <= Money.maxTransactionAmount }) else { return nil }
        return (n, w, s)
    }

    var limitsTotal: Decimal? {
        parsedLimits.map { $0.needs + $0.wants + $0.savings }
    }

    var limitsBalance: LimitsBalance {
        guard let total = limitsTotal, let income = budget?.monthlyIncome.amount else { return .invalid }
        let rest = income - total
        if abs(rest) <= Self.limitsTolerance { return .balanced }
        return rest > 0 ? .leftToAllocate(rest) : .over(-rest)
    }

    /// Valid, adds up to the income, and differs from what is stored.
    var canSaveLimits: Bool {
        guard !isSavingLimits, limitsBalance == .balanced, let l = parsedLimits, let b = budget else { return false }
        return (l.needs, l.wants, l.savings) != (b.allocatedNeeds.amount, b.allocatedWants.amount, b.allocatedSavings.amount)
    }

    /// PATCH all three limits; on failure the typed values stay.
    /// Returns true when the sheet can close.
    @discardableResult
    func saveLimits() async -> Bool {
        guard canSaveLimits, let l = parsedLimits, let current = budget else { return false }
        isSavingLimits = true
        limitsError = nil
        defer { isSavingLimits = false }
        do {
            budget = try await budgetRepository.updateAllocations(budgetId: current.id, needs: l.needs,
                                                                   wants: l.wants, savings: l.savings)
            notifications.post(name: .budgetDidChange, object: nil)
            return true
        } catch NetworkError.httpError(422, let detail) {
            budget = current
            limitsError = Self.limitsValidationMessage(detail)
            return false
        } catch {
            budget = current
            limitsError = error.userMessage(fallback: "Couldn't save the limits. Please try again.".localized)
            return false
        }
    }

    /// The API's English validation texts in the user's words.
    static func limitsValidationMessage(_ detail: String?) -> String {
        let text = (detail ?? "").lowercased()
        if text.contains("must sum to") || text.contains("add up") {
            return "The limits must add up to the monthly income.".localized
        }
        if text.contains("greater than or equal to 0") { return "A limit can't be negative.".localized }
        if text.contains("decimal places") { return "Use at most 2 decimals.".localized }
        if text.contains("less than or equal") { return "One of the limits is too large.".localized }
        if text.contains("sent together") { return "Fill in all three limits.".localized }
        return "Check the limits and try again.".localized
    }

    private static func round2(_ value: Decimal) -> Decimal {
        var input = value, output = Decimal()
        NSDecimalRound(&output, &input, 2, .plain)
        return output
    }

    /// Digits without grouping ("8500", "8499,5"), like the income field.
    private static func plain(_ value: Decimal) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        f.locale = .current
        return f.string(from: value as NSDecimalNumber) ?? "\(value)"
    }

    /// FastAPI's "Input should be greater than 0" / "less than or equal to …" in plain words.
    static func incomeValidationMessage(_ detail: String?) -> String {
        let text = (detail ?? "").lowercased()
        if text.contains("greater than") { return "Income must be greater than zero".localized }
        if text.contains("less than or equal") { return "Income is too large".localized }
        return detail?.isEmpty == false ? detail! : "Check the amount and try again.".localized
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadBudget() }
            group.addTask { await self.loadTransactions() }
        }
        isLoading = false
    }

    private func loadBudget() async {
        do {
            budget = try await budgetRepository.getCurrentBudget()
            hasBudget = true
            loadError = nil
        } catch NetworkError.httpError(404, _) {
            budget = nil
            hasBudget = false
            loadError = nil
        } catch {
            // Keep whatever we had; only block the screen when there is nothing to show.
            loadError = error.userMessage(fallback: "Could not load budget".localized)
        }
    }

    private func loadTransactions() async {
        do {
            transactions = try await fetchTransactionsUseCase.executeForCurrentMonth()
        } catch {
            // Surface the error instead of showing zero spent.
            errorMessage = error.userMessage(fallback: "Couldn't load transactions. Please try again.".localized)
        }
    }

    func createBudget() async {
        guard let income = Money.parseUserAmount(incomeText) else {
            createError = "Enter a valid income amount".localized
            return
        }
        // budgets.monthly_income is NUMERIC(10, 2) too; the API has no upper bound and overflows (500).
        guard income <= Money.maxTransactionAmount else {
            createError = "Amount is too large".localized
            return
        }
        isCreating = true
        createError = nil

        let calendar = Calendar.current
        let now = Date()
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let end = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: start)!

        do {
            budget = try await budgetRepository.createBudget(
                monthlyIncome: Money(amount: income, currency: "UAH"),
                periodStartDate: start,
                periodEndDate: end
            )
            hasBudget = true
            incomeText = ""
        } catch {
            createError = error.localizedDescription
        }
        isCreating = false
    }

    // Real spending per category from loaded transactions
    /// The group's share of the budget (nil without a budget).
    func allocated(_ category: BudgetCategory) -> Money? {
        guard let budget else { return nil }
        switch category {
        case .needs: return budget.allocatedNeeds
        case .wants: return budget.allocatedWants
        case .savings: return budget.allocatedSavings
        }
    }

    var needsSpent: Money { spentFor(.needs) }
    var wantsSpent: Money { spentFor(.wants) }
    var savingsSpent: Money { spentFor(.savings) }

    /// Spent amount by size; bank expenses are negative.
    func spentFor(_ category: BudgetCategory) -> Money {
        Money(amount: transactions.spent(in: category), currency: budget?.monthlyIncome.currency ?? "UAH")
    }
}

// MARK: - One category's transactions this month

/// The screen behind a tapped "Needs / Wants / Savings" card: this month's transactions of that
/// group, filtered by the API (`category=`), a page at a time.
@MainActor
final class CategoryTransactionsViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}

    static let pageSize = 50

    let category: BudgetCategory
    @Published private(set) var transactions: [Transaction] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = false
    @Published private(set) var hasLoaded = false
    /// First page failed: full-screen error with Retry.
    @Published var loadError: String?
    /// A later page failed: banner, the rows already shown stay.
    @Published var errorMessage: String?

    private var page = 1
    private let repository: TransactionRepositoryProtocol
    private let notifications: NotificationCenter
    private let now: () -> Date
    private let calendar: Calendar

    init(category: BudgetCategory,
         transactionRepository: TransactionRepositoryProtocol = TransactionRepository(),
         notifications: NotificationCenter = .default,
         now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current) {
        self.category = category
        self.repository = transactionRepository
        self.notifications = notifications
        self.now = now
        self.calendar = calendar
    }

    /// First and last day of the month that contains Kyiv's "today" (the API's date), in the
    /// user's calendar, so a phone ahead of Kyiv after midnight does not ask for next month.
    var monthBounds: (first: Date, last: Date)? {
        FetchTransactionsUseCase.monthBounds(for: Transaction.latestAllowedDate(now: now(), calendar: calendar),
                                             calendar: calendar)
    }

    /// Loaded, nothing failed, nothing there.
    var isEmpty: Bool { hasLoaded && loadError == nil && transactions.isEmpty }

    func load() async {
        guard !isLoading, let bounds = monthBounds else { return }
        isLoading = true
        defer { isLoading = false; hasLoaded = true }
        do {
            let batch = try await repository.fetch(startDate: bounds.first, endDate: bounds.last,
                                                   category: category, page: 1, pageSize: Self.pageSize)
            transactions = batch
            page = 1
            hasMore = batch.count == Self.pageSize
            loadError = nil
            errorMessage = nil
        } catch {
            if transactions.isEmpty {
                loadError = error.userMessage(fallback: "Couldn't load transactions. Please try again.".localized)
            } else {
                errorMessage = error.userMessage(fallback: "Couldn't load transactions. Please try again.".localized)
            }
        }
    }

    /// Call from the last row's `onAppear`.
    func loadMoreIfNeeded(current: Transaction) async {
        guard hasMore, !isLoadingMore, current.id == transactions.last?.id, let bounds = monthBounds else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let batch = try await repository.fetch(startDate: bounds.first, endDate: bounds.last,
                                                   category: category, page: page + 1, pageSize: Self.pageSize)
            let known = Set(transactions.map(\.id))
            transactions += batch.filter { !known.contains($0.id) }
            page += 1
            hasMore = batch.count == Self.pageSize
        } catch {
            errorMessage = error.userMessage(fallback: "Couldn't load transactions. Please try again.".localized)
        }
    }

    /// Same as editing from the full list; the Budget tab and the dashboard reload too.
    /// Returns an error for the sheet, nil when saved.
    func update(_ transaction: Transaction) async -> String? {
        do {
            let saved = try await repository.update(transaction)
            if saved.category != category {
                transactions.removeAll { $0.id == saved.id }      // moved to another group
            } else if let index = transactions.firstIndex(where: { $0.id == saved.id }) {
                transactions[index] = saved
            }
            notifications.post(name: .transactionsDidChange, object: nil)
            return nil
        } catch {
            return error.userMessage(fallback: "Could not save changes".localized)
        }
    }
}
