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
        return transactionsToReturn
    }

    func create(_ transaction: Transaction) async throws -> Transaction {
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

    func delete(id: String) async throws {
        if let errorToThrow { throw errorToThrow }
        deletedIds.append(id)
    }

    func syncMonobank() async throws -> Int {
        if let errorToThrow { throw errorToThrow }
        return syncCountToReturn
    }
}
