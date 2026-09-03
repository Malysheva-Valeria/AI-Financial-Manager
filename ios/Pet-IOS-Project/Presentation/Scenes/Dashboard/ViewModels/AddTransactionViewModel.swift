//
//  AddTransactionViewModel.swift
//  Pet-IOS-Project
//
//  ViewModel for Add Transaction Screen
//

import Foundation
import Combine

@MainActor
class AddTransactionViewModel: ObservableObject {
    // MARK: - Published Properties
    
    @Published var amount: String = ""
    @Published var selectedType: TransactionType = .expense
    @Published var selectedCategory: Category = .groceries
    @Published var selectedSource: TransactionSource = .cashManual
    @Published var description: String = ""
    @Published var transactionDate: Date = Date()
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var isSaved: Bool = false
    
    // MARK: - Use Case
    
    private let createTransactionUseCase = CreateTransactionUseCase()
    
    // MARK: - Computed Properties
    
    var availableCategories: [Category] {
        Category.systemCategories.filter { category in
            switch selectedType {
            case .income:
                return category.budgetCategory == .savings
            case .expense:
                return true
            }
        }
    }
    
    var isFormValid: Bool {
        guard let amountValue = Decimal(string: amount), amountValue > 0 else {
            return false
        }
        return true
    }
    
    // MARK: - Actions
    
    func saveTransaction() async {
        guard isFormValid else {
            errorMessage = "Please enter valid amount"
            return
        }
        
        guard let amountValue = Decimal(string: amount) else { return }
        
        isLoading = true
        errorMessage = nil
        
        do {
            let money = Money(amount: amountValue, currency: "UAH")
            let transaction = try await createTransactionUseCase.execute(
                type: selectedType,
                amount: money,
                source: selectedSource,
                category: selectedCategory.budgetCategory,
                description: description.isEmpty ? nil : description,
                transactionDate: transactionDate
            )
            
            isSaved = true
            print("✅ Transaction saved: \(transaction.id)")
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }
    
    func updateType(_ type: TransactionType) {
        selectedType = type
        // Auto-select first available category
        if let firstCategory = availableCategories.first {
            selectedCategory = firstCategory
        }
    }
}
