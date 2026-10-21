//
//  TransactionEndpoint.swift
//  Pet-IOS-Project
//
//  Transaction API Endpoints (maps to /api/v1/transactions/*)
//

import Foundation

protocol TransactionEndpointProtocol {
    func getTransactions(page: Int, pageSize: Int, startDate: Date?, endDate: Date?) async throws -> TransactionListResponse
    func createTransaction(_ transaction: Transaction) async throws -> TransactionDTO
    func getTransaction(id: String) async throws -> TransactionDTO
    func updateTransaction(_ transaction: Transaction) async throws -> TransactionDTO
    func deleteTransaction(id: String) async throws
    func syncMonobankTransactions() async throws -> MonobankSyncResponse
}

class TransactionEndpoint: TransactionEndpointProtocol {
    private let client = APIClient.shared
    
    /// GET /api/v1/transactions/
    func getTransactions(
        page: Int = 1,
        pageSize: Int = 50,
        startDate: Date? = nil,
        endDate: Date? = nil
    ) async throws -> TransactionListResponse {
        var endpoint = "/transactions/?page=\(page)&per_page=\(pageSize)"
        
        if let start = startDate {
            let dateStr = ISO8601DateFormatter().string(from: start)
            endpoint += "&start_date=\(dateStr)"
        }
        
        if let end = endDate {
            let dateStr = ISO8601DateFormatter().string(from: end)
            endpoint += "&end_date=\(dateStr)"
        }
        
        return try await client.request(endpoint)
    }
    
    /// POST /api/v1/transactions/
    func createTransaction(_ transaction: Transaction) async throws -> TransactionDTO {
        let request = CreateTransactionRequest.from(transaction: transaction)
        return try await client.request(
            "/transactions/",
            method: .post,
            body: request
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
