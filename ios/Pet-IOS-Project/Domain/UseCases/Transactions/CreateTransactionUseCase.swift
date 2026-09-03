//
//  CreateTransactionUseCase.swift
//  Pet-IOS-Project
//
//  Use Case: Create Transaction
//

import Foundation

class CreateTransactionUseCase {
    private let transactionEndpoint = TransactionEndpoint()
    
    /// Execute transaction creation
    func execute(
        type: TransactionType,
        amount: Money,
        source: TransactionSource,
        category: BudgetCategory,
        description: String?,
        transactionDate: Date = Date()
    ) async throws -> Transaction {
        // Validate amount
        guard amount.isPositive else {
            throw ValidationError.emptyField
        }
        
        // Create transaction entity (userId is resolved by backend from the JWT token)
        let transaction = Transaction(
            userId: "",
            type: type,
            amount: amount,
            source: source,
            category: category,
            description: description,
            transactionDate: transactionDate
        )
        
        // Call API
        let dto = try await transactionEndpoint.createTransaction(transaction)
        
        // Convert to Domain
        guard let created = dto.toDomain() else {
            throw NetworkError.decodingError(NSError(domain: "CreateTransactionUseCase", code: 0))
        }
        
        return created
    }
}
