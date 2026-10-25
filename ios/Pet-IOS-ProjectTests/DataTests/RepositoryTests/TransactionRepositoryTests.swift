//
//  TransactionRepositoryTests.swift
//  Pet-IOS-ProjectTests
//

import XCTest
@testable import Pet_IOS_Project

// MARK: - Mock TransactionEndpoint

final class MockTransactionEndpoint: TransactionEndpointProtocol {
    var listResponseToReturn = TransactionListResponse(items: [], total: 0, page: 1, perPage: 20, totalPages: 1)
    var createResponseToReturn: TransactionDTO?
    var errorToThrow: Error?
    var deletedId: String?
    var syncResponseToReturn = MonobankSyncResponse(synced: 0, skipped: 0)

    func getTransactions(page: Int, pageSize: Int, startDate: Date?, endDate: Date?) async throws -> TransactionListResponse {
        if let errorToThrow { throw errorToThrow }
        return listResponseToReturn
    }

    var lastIdempotencyKey: String?

    func createTransaction(_ transaction: Transaction, idempotencyKey: String?) async throws -> TransactionDTO {
        lastIdempotencyKey = idempotencyKey
        if let errorToThrow { throw errorToThrow }
        return createResponseToReturn ?? MockData.transactionDTO()
    }

    var updatedTransaction: Transaction?

    func updateTransaction(_ transaction: Transaction) async throws -> TransactionDTO {
        if let errorToThrow { throw errorToThrow }
        updatedTransaction = transaction
        return MockData.transactionDTO(id: transaction.id, description: transaction.description)
    }

    func getTransaction(id: String) async throws -> TransactionDTO {
        if let errorToThrow { throw errorToThrow }
        return MockData.transactionDTO(id: id)
    }

    func deleteTransaction(id: String) async throws {
        if let errorToThrow { throw errorToThrow }
        deletedId = id
    }

    func syncMonobankTransactions() async throws -> MonobankSyncResponse {
        if let errorToThrow { throw errorToThrow }
        return syncResponseToReturn
    }
}

// MARK: - Tests

final class TransactionRepositoryTests: XCTestCase {

    func test_fetch_convertsDTOsToDomainTransactions() async throws {
        let mock = MockTransactionEndpoint()
        mock.listResponseToReturn = TransactionListResponse(
            items: [MockData.transactionDTO(id: "1"), MockData.transactionDTO(id: "2")],
            total: 2, page: 1, perPage: 20, totalPages: 1
        )
        let repo = TransactionRepository(endpoint: mock)

        let result = try await repo.fetch(startDate: nil, endDate: nil, page: 1, pageSize: 20)

        XCTAssertEqual(result.map(\.id), ["1", "2"])
    }

    func test_fetch_dropsTransactionsThatFailToDecode() async throws {
        let mock = MockTransactionEndpoint()
        mock.listResponseToReturn = TransactionListResponse(
            items: [
                MockData.transactionDTO(id: "1"),
                MockData.transactionDTO(id: "2", type: "NOT_A_REAL_TYPE"), // toDomain() -> nil
            ],
            total: 2, page: 1, perPage: 20, totalPages: 1
        )
        let repo = TransactionRepository(endpoint: mock)

        let result = try await repo.fetch(startDate: nil, endDate: nil, page: 1, pageSize: 20)

        XCTAssertEqual(result.map(\.id), ["1"])
    }

    func test_create_returnsDecodedTransaction() async throws {
        let mock = MockTransactionEndpoint()
        mock.createResponseToReturn = MockData.transactionDTO(id: "99", amount: 250)
        let repo = TransactionRepository(endpoint: mock)

        let created = try await repo.create(MockData.transaction(), idempotencyKey: nil)

        XCTAssertEqual(created.id, "99")
        XCTAssertEqual(created.amount.amount, 250)
    }

    func test_create_throwsDecodingErrorWhenResponseIsMalformed() async {
        let mock = MockTransactionEndpoint()
        mock.createResponseToReturn = MockData.transactionDTO(type: "NOT_A_REAL_TYPE")
        let repo = TransactionRepository(endpoint: mock)

        do {
            _ = try await repo.create(MockData.transaction(), idempotencyKey: nil)
            XCTFail("Expected decodingError to be thrown")
        } catch let error as NetworkError {
            if case .decodingError = error { return }
            XCTFail("Unexpected error: \(error)")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_delete_forwardsIdToEndpoint() async throws {
        let mock = MockTransactionEndpoint()
        let repo = TransactionRepository(endpoint: mock)

        try await repo.delete(id: "42")

        XCTAssertEqual(mock.deletedId, "42")
    }

    func test_syncMonobank_returnsSyncedCount() async throws {
        let mock = MockTransactionEndpoint()
        mock.syncResponseToReturn = MonobankSyncResponse(synced: 7, skipped: 2)
        let repo = TransactionRepository(endpoint: mock)

        let count = try await repo.syncMonobank()

        XCTAssertEqual(count, 7)
    }

    func test_fetch_propagatesEndpointError() async {
        let mock = MockTransactionEndpoint()
        mock.errorToThrow = NetworkError.unauthorized
        let repo = TransactionRepository(endpoint: mock)

        do {
            _ = try await repo.fetch(startDate: nil, endDate: nil, page: 1, pageSize: 20)
            XCTFail("Expected error to be thrown")
        } catch let error as NetworkError {
            if case .unauthorized = error { return }
            XCTFail("Unexpected error: \(error)")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_update_sendsTransactionAndReturnsDomainModel() async throws {
        let mock = MockTransactionEndpoint()
        let repo = TransactionRepository(endpoint: mock)
        let tx = MockData.transaction(id: "7", description: "Edited")

        let result = try await repo.update(tx)

        XCTAssertEqual(mock.updatedTransaction?.id, "7")
        XCTAssertEqual(result.id, "7")
        XCTAssertEqual(result.description, "Edited")
    }
}
