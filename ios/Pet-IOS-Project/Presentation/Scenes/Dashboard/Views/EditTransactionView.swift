// Edit a transaction; bank imports keep amount and date.

import SwiftUI

struct EditTransactionView: View {
    let original: Transaction
    // @MainActor avoids a crash through the nonisolated async thunk.
    let onSave: @MainActor (Transaction) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var amountText: String
    @State private var descriptionText: String
    @State private var category: BudgetCategory
    /// Subcategory key ("groceries"), "" for none.
    @State private var subcategory: String
    @State private var date: Date
    @State private var isSaving = false
    @State private var saveError: String?

    init(transaction: Transaction, onSave: @escaping @MainActor (Transaction) async -> String?) {
        self.original = transaction
        self.onSave = onSave
        // The size only: bank imports store expenses as negative numbers ("-1500"), which the
        // amount check rejects, so their Save button stayed disabled for good.
        _amountText = State(initialValue: "\(transaction.spentAmount)")
        _descriptionText = State(initialValue: transaction.description ?? "")
        _category = State(initialValue: transaction.category)
        _subcategory = State(initialValue: Category.forSubcategory(transaction.subcategory)?.key
                             ?? (transaction.subcategory ?? ""))
        _date = State(initialValue: transaction.transactionDate)
    }

    // Same rule as the backend: only rows imported from the bank statement are locked.
    private var isBankImported: Bool { original.monobankTransactionId != nil }

    private var parsedAmount: Decimal? {
        if isBankImported { return original.spentAmount }      // locked: the statement's figure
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
                    .onChange(of: category) { _, group in
                        // "Groceries" under Savings would make no sense: a new group drops it.
                        if let picked = Category.forSubcategory(subcategory), picked.budgetCategory != group {
                            subcategory = ""
                        }
                    }
                    Picker("Subcategory".localized, selection: $subcategory) {
                        Text("None".localized).tag("")
                        ForEach(Category.systemCategories.filter { $0.budgetCategory == category }, id: \.key) {
                            Text($0.localizedName).tag($0.key)
                        }
                        // A label from elsewhere (another app version) stays selectable as it is.
                        if !subcategory.isEmpty, Category.forSubcategory(subcategory) == nil {
                            Text(subcategory).tag(subcategory)
                        }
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
        edited.amount = original.amountKeepingSign(size: amount)
        // An empty string clears the note; nil would be omitted and keep it.
        edited.description = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.category = category
        // nil leaves the stored value alone; "" clears one the row had.
        let hadSubcategory = !(original.subcategory ?? "").isEmpty
        edited.subcategory = subcategory.isEmpty ? (hadSubcategory ? "" : nil) : subcategory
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
