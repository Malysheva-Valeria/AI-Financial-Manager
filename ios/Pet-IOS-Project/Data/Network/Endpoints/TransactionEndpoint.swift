// Transactions API (/api/v1/transactions).

import Foundation

protocol TransactionEndpointProtocol {
    /// `category`: only this 50/30/20 group (NEEDS / WANTS / SAVINGS); nil for all.
    func getTransactions(page: Int, pageSize: Int, startDate: Date?, endDate: Date?,
                         category: BudgetCategory?) async throws -> TransactionListResponse
    /// `idempotencyKey`: the same key for every attempt to save one transaction (see AddTransactionViewModel).
    func createTransaction(_ transaction: Transaction, idempotencyKey: String?) async throws -> TransactionDTO
    func getTransaction(id: String) async throws -> TransactionDTO
    func updateTransaction(_ transaction: Transaction) async throws -> TransactionDTO
    func deleteTransaction(id: String) async throws
    func syncMonobankTransactions() async throws -> MonobankSyncResponse
}

class TransactionEndpoint: TransactionEndpointProtocol {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let client: APIClient

    init(client: APIClient = .shared) {
        self.client = client
    }

    /// Dates are inclusive calendar days (YYYY-MM-DD) in the user's calendar.
    static func listPath(page: Int, pageSize: Int, startDate: Date?, endDate: Date?,
                         category: BudgetCategory? = nil, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        var path = "/transactions/?page=\(page)&per_page=\(pageSize)"
        if let startDate { path += "&start_date=\(formatter.string(from: startDate))" }
        if let endDate { path += "&end_date=\(formatter.string(from: endDate))" }
        if let category { path += "&category=\(category.rawValue)" }
        return path
    }

    /// GET /api/v1/transactions/
    func getTransactions(
        page: Int = 1,
        pageSize: Int = 50,
        startDate: Date? = nil,
        endDate: Date? = nil,
        category: BudgetCategory? = nil
    ) async throws -> TransactionListResponse {
        let endpoint = Self.listPath(page: page, pageSize: pageSize, startDate: startDate, endDate: endDate,
                                     category: category)
        return try await client.request(endpoint)
    }
    
    /// POST /api/v1/transactions/
    func createTransaction(_ transaction: Transaction, idempotencyKey: String?) async throws -> TransactionDTO {
        let request = CreateTransactionRequest.from(transaction: transaction)
        return try await client.request(
            "/transactions/",
            method: .post,
            body: request,
            headers: idempotencyKey.map { [APIClient.idempotencyHeader: $0] } ?? [:]
        )
    }
    
    /// GET /api/v1/transactions/{id}
    func getTransaction(id: String) async throws -> TransactionDTO {
        return try await client.request("/transactions/\(id)")
    }

    /// PUT /api/v1/transactions/{id}
    /// Backend applies amount, description, category and date.
    func updateTransaction(_ transaction: Transaction) async throws -> TransactionDTO {
        return try await client.request(
            "/transactions/\(transaction.id)",
            method: .put,
            body: CreateTransactionRequest.from(transaction: transaction, forUpdate: true)
        )
    }

    /// DELETE /api/v1/transactions/{id} (soft delete)
    func deleteTransaction(id: String) async throws {
        struct EmptyResponse: Codable {}
        let _: EmptyResponse = try await client.request(
            "/transactions/\(id)",
            method: .delete
        )
    }
    
    /// POST /api/v1/transactions/sync
    /// Trigger Monobank sync for AUTO mode users
    func syncMonobankTransactions() async throws -> MonobankSyncResponse {
        return try await client.request(
            "/transactions/sync",
            method: .post
        )
    }
}
