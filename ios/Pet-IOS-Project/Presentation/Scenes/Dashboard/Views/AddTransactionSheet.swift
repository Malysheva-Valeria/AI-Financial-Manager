//
//  AddTransactionSheet.swift
//  Pet-IOS-Project
//
//  Add Transaction Screen with Category Picker
//

import SwiftUI

struct AddTransactionView: View {
    @StateObject private var viewModel = AddTransactionViewModel()
    @Environment(\.dismiss) private var dismiss
    @FocusState private var amountFieldFocused: Bool
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color.appBackground
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Type Toggle
                        HStack(spacing: 12) {
                            TypeButton(
                                type: .expense,
                                isSelected: viewModel.selectedType == .expense,
                                action: { viewModel.updateType(.expense) }
                            )
                            
                            TypeButton(
                                type: .income,
                                isSelected: viewModel.selectedType == .income,
                                action: { viewModel.updateType(.income) }
                            )
                        }
                        .padding(.horizontal)
                        .padding(.top)
                        
                        // Amount Input
                        VStack(spacing: 8) {
                            TextField("0", text: $viewModel.amount)
                                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .minimumScaleFactor(0.4).lineLimit(1)
                                .foregroundColor(.appTextPrimary)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.center)
                                .focused($amountFieldFocused)
                            
                            Text("UAH")
                                .font(.title3)
                                .foregroundColor(.appTextSecondary)
                        }
                        .padding()
                        
                        // Category Picker
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Category")
                                .font(.headline)
                                .foregroundColor(.appTextPrimary)
                                .padding(.horizontal)
                            
                            LazyVGrid(columns: [
                                GridItem(.flexible()),
                                GridItem(.flexible()),
                                GridItem(.flexible())
                            ], spacing: 12) {
                                ForEach(viewModel.availableCategories, id: \.id) { category in
                                    CategoryButton(
                                        category: category,
                                        isSelected: viewModel.selectedCategory == category,
                                        action: { viewModel.selectedCategory = category }
                                    )
                                }
                            }
                            .padding(.horizontal)
                        }
                        
                        // Description
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Description (optional)")
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                                .padding(.horizontal)
                            
                            TextField("Add note", text: $viewModel.description)
                                .textFieldStyle(DarkTextFieldStyle())
                                .padding(.horizontal)
                                // Cap at the API limit instead of failing on Save with a raw 422.
                                .onChange(of: viewModel.description) { _, text in
                                    if text.count > Transaction.maxDescriptionLength {
                                        viewModel.description = String(text.prefix(Transaction.maxDescriptionLength))
                                    }
                                }
                        }
                        
                        // Payment method
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Paid with".localized)
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                                .padding(.horizontal)

                            Picker("Paid with".localized, selection: $viewModel.selectedSource) {
                                Text("Cash".localized).tag(TransactionSource.cashManual)
                                Text("Card".localized).tag(TransactionSource.cardAuto)
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal)
                        }

                        // Date Picker
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Date")
                                .font(.subheadline)
                                .foregroundColor(.appTextSecondary)
                                .padding(.horizontal)
                            
                            DatePicker("", selection: $viewModel.transactionDate, in: ...viewModel.latestAllowedDate, displayedComponents: .date)
                                .datePickerStyle(.compact)
                                .colorScheme(.dark)
                                .padding()
                                .background(Color.appInputBackground)
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.appBorder, lineWidth: 1)
                                )
                                .padding(.horizontal)
                        }
                        
                        // Error Message
                        if let error = viewModel.errorMessage {
                            Text(error)
                                .font(.footnote)
                                .foregroundColor(.appError)
                                .padding(.horizontal)
                        }
                        
                        // Save Button
                        Button(action: {
                            amountFieldFocused = false
                            Task {
                                await viewModel.saveTransaction()
                                if viewModel.isSaved {
                                    dismiss()
                                }
                            }
                        }) {
                            if viewModel.isLoading {
                                ProgressView()
                                    .tint(.appBackground)
                            } else {
                                Text("Save Transaction")
                                    .fontWeight(.semibold)
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!viewModel.isFormValid || viewModel.isLoading)
                        .padding(.horizontal)
                        .padding(.bottom, 32)
                    }
                }
            }
            .navigationTitle("Add Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark")
                            .foregroundColor(.appTextSecondary)
                    }
                    .accessibilityLabel("Close".localized)
                }
            }
            .toolbarBackground(Color.appSurface, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            amountFieldFocused = true
        }
    }
}

// MARK: - Type Button

struct TypeButton: View {
    let type: TransactionType
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: type == .expense ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                    .font(.title3)
                
                Text(type == .expense ? "Expense" : "Income")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(isSelected ? Color.appAccent : Color.appInputBackground)
            .foregroundColor(isSelected ? .appBackground : .appTextSecondary)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.appAccent : Color.appBorder, lineWidth: isSelected ? 2 : 1)
            )
        }
    }
}

// MARK: - Category Button

struct CategoryButton: View {
    let category: Category
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: category.icon)
                    .font(.title2)
                
                Text(category.localizedName)
                    .font(.caption)
                    .fontWeight(.medium)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(isSelected ? Color.appAccent : Color.appInputBackground)
            .foregroundColor(isSelected ? .appBackground : .appTextSecondary)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.appAccent : Color.appBorder, lineWidth: isSelected ? 2 : 1)
            )
        }
    }
}

#Preview {
    AddTransactionView()
}
