//
//  TransactionEndpoint.swift
//  Pet-IOS-Project
//
//  Transaction API Endpoints (maps to /api/v1/transactions/*)
//

import Foundation

protocol TransactionEndpointProtocol {
    func getTransactions(page: Int, pageSize: Int, startDate: Date?, endDate: Date?) async throws -> TransactionListResponse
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

    /// `start_date` / `end_date` are calendar days (YYYY-MM-DD, both inclusive) in the user's
    /// calendar. ISO8601DateFormatter wrote a UTC instant ("2026-09-30T21:00:00Z" for 1 October
    /// in Kyiv), which the API rejected and which named the wrong day anyway.
    static func listPath(page: Int, pageSize: Int, startDate: Date?, endDate: Date?,
                         calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        var path = "/transactions/?page=\(page)&per_page=\(pageSize)"
        if let startDate { path += "&start_date=\(formatter.string(from: startDate))" }
        if let endDate { path += "&end_date=\(formatter.string(from: endDate))" }
        return path
    }

    /// GET /api/v1/transactions/
    func getTransactions(
        page: Int = 1,
        pageSize: Int = 50,
        startDate: Date? = nil,
        endDate: Date? = nil
    ) async throws -> TransactionListResponse {
        let endpoint = Self.listPath(page: page, pageSize: pageSize, startDate: startDate, endDate: endDate)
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
            body: CreateTransactionRequest.from(transaction: transaction)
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
