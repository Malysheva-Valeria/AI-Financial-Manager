//
//  TransactionRepositoryProtocol.swift
//  Pet-IOS-Project
//

import Foundation

protocol TransactionRepositoryProtocol {
    func fetch(startDate: Date?, endDate: Date?, page: Int, pageSize: Int) async throws -> [Transaction]
    func create(_ transaction: Transaction) async throws -> Transaction
    func update(_ transaction: Transaction) async throws -> Transaction
    func delete(id: String) async throws
    func syncMonobank() async throws -> Int
}
