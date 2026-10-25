//
//  MockTransactionRepository.swift
//  Pet-IOS-ProjectTests
//

import Foundation
@testable import Pet_IOS_Project

final class MockTransactionRepository: TransactionRepositoryProtocol {
    var transactionsToReturn: [Transaction] = []
    var createdTransaction: Transaction?
    var deletedIds: [String] = []
    var syncCountToReturn = 0
    var errorToThrow: Error?

    var lastFetchStartDate: Date?
    var lastFetchEndDate: Date?
    var lastFetchPage: Int?
    var lastFetchPageSize: Int?

    func fetch(startDate: Date?, endDate: Date?, page: Int, pageSize: Int) async throws -> [Transaction] {
        lastFetchStartDate = startDate
        lastFetchEndDate = endDate
        lastFetchPage = page
        lastFetchPageSize = pageSize
        if let errorToThrow { throw errorToThrow }
        if let pages {
            fetchedPages.append(page)
            return page <= pages.count ? pages[page - 1] : []
        }
        return transactionsToReturn
    }

    /// When set, `fetch` serves these as consecutive API pages (page 1 = pages[0]).
    var pages: [[Transaction]]?
    private(set) var fetchedPages: [Int] = []

    private(set) var createCalls = 0
    /// Idempotency key and note of every create attempt, in order.
    private(set) var createdKeysAndNotes: [(key: String?, note: String?)] = []

    func create(_ transaction: Transaction, idempotencyKey: String?) async throws -> Transaction {
        createCalls += 1
        createdKeysAndNotes.append((idempotencyKey, transaction.description))
        if let errorToThrow { throw errorToThrow }
        let created = createdTransaction ?? transaction
        return created
    }

    var updatedTransactions: [Transaction] = []

    func update(_ transaction: Transaction) async throws -> Transaction {
        if let errorToThrow { throw errorToThrow }
        updatedTransactions.append(transaction)
        return transaction
    }

    /// Fails only deletes (fetch keeps working).
    var deleteError: Error?

    func delete(id: String) async throws {
        if let errorToThrow { throw errorToThrow }
        if let deleteError { throw deleteError }
        deletedIds.append(id)
    }

    func syncMonobank() async throws -> Int {
        if let errorToThrow { throw errorToThrow }
        return syncCountToReturn
    }
}
