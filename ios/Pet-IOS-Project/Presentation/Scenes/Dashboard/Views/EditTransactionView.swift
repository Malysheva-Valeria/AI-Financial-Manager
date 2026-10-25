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
    // Explicitly @MainActor: as a plain `async` closure (nonisolated(nonsending) under
    // approachable concurrency) the call went through an ImplicitActor thunk that handed
    // a corrupted Transaction to the repository and crashed on Save.
    let onSave: @MainActor (Transaction) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var amountText: String
    @State private var descriptionText: String
    @State private var category: BudgetCategory
    @State private var date: Date
    @State private var isSaving = false
    @State private var saveError: String?

    init(transaction: Transaction, onSave: @escaping @MainActor (Transaction) async -> String?) {
        self.original = transaction
        self.onSave = onSave
        _amountText = State(initialValue: "\(transaction.amount.amount)")
        _descriptionText = State(initialValue: transaction.description ?? "")
        _category = State(initialValue: transaction.category)
        _date = State(initialValue: transaction.transactionDate)
    }

    // Same rule as the backend: only rows imported from the bank statement are locked.
    private var isBankImported: Bool { original.monobankTransactionId != nil }

    private var parsedAmount: Decimal? {
        guard let value = Money.parseUserAmount(amountText),
              value <= Money.maxTransactionAmount else { return nil }   // Save stays disabled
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
                        .onChange(of: descriptionText) { _, text in
                            if text.count > Transaction.maxDescriptionLength {
                                descriptionText = String(text.prefix(Transaction.maxDescriptionLength))
                            }
                        }
                    Picker("Category".localized, selection: $category) {
                        ForEach(BudgetCategory.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    DatePicker("Date".localized, selection: $date, in: ...Transaction.latestAllowedDate(), displayedComponents: .date)
                        .disabled(isBankImported)
                } footer: {
                    if isBankImported {
                        Text("Imported from your bank: amount and date can't be changed.".localized)
                    }
                }
                if let saveError {
                    Section {
                        Label(saveError, systemImage: "exclamationmark.triangle")
                            .foregroundColor(.appError)
                            .font(.footnote)
                    }
                }
            }
            // Match the app's dark theme (a bare Form used the light system background).
            .scrollContentBackground(.hidden)
            .background(Color.appBackground)
            .navigationTitle("Edit transaction".localized)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel".localized) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save".localized) { Task { await save() } }
                            .disabled(parsedAmount == nil)
                    }
                }
            }
        }
    }

    private func save() async {
        guard let amount = parsedAmount else { return }
        isSaving = true
        var edited = original
        edited.amount = Money(amount: amount, currency: original.amount.currency)
        // An empty string (not nil) clears the note: nil is left out of the body and the API
        // would keep the old text. The list then shows the category instead.
        edited.description = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.category = category
        edited.transactionDate = date
        saveError = nil
        if let error = await onSave(edited) {
            saveError = error          // stays open and says why
        } else {
            dismiss()
        }
        isSaving = false
    }
}
