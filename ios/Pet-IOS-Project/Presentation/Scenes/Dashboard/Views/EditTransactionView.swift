//
//  EditTransactionView.swift
//  Pet-IOS-Project
//
//  Edit an existing transaction. Bank-imported transactions keep their amount and
//  date (they mirror the bank statement); description and category stay editable.
//

import SwiftUI

struct EditTransactionView: View {
    let original: Transaction
    let onSave: (Transaction) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var amountText: String
    @State private var descriptionText: String
    @State private var category: BudgetCategory
    @State private var date: Date
    @State private var isSaving = false

    init(transaction: Transaction, onSave: @escaping (Transaction) async -> Bool) {
        self.original = transaction
        self.onSave = onSave
        _amountText = State(initialValue: "\(transaction.amount.amount)")
        _descriptionText = State(initialValue: transaction.description ?? "")
        _category = State(initialValue: transaction.category)
        _date = State(initialValue: transaction.transactionDate)
    }

    private var isBankImported: Bool { original.isAutomatic() }

    private var parsedAmount: Decimal? {
        let normalized = amountText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized), value > 0 else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Amount".localized, text: $amountText)
                        .keyboardType(.decimalPad)
                        .disabled(isBankImported)
                    TextField("Description".localized, text: $descriptionText)
                    Picker("Category".localized, selection: $category) {
                        ForEach(BudgetCategory.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    DatePicker("Date".localized, selection: $date, in: ...Date(), displayedComponents: .date)
                        .disabled(isBankImported)
                } footer: {
                    if isBankImported {
                        Text("Imported from your bank: amount and date can't be changed.".localized)
                    }
                }
            }
            .navigationTitle("Edit transaction".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel".localized) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save".localized) { Task { await save() } }
                        .disabled(parsedAmount == nil || isSaving)
                }
            }
        }
    }

    private func save() async {
        guard let amount = parsedAmount else { return }
        isSaving = true
        var edited = original
        edited.amount = Money(amount: amount, currency: original.amount.currency)
        edited.description = descriptionText.trimmingCharacters(in: .whitespaces).isEmpty ? nil : descriptionText
        edited.category = category
        edited.transactionDate = date
        if await onSave(edited) { dismiss() }
        isSaving = false
    }
}
