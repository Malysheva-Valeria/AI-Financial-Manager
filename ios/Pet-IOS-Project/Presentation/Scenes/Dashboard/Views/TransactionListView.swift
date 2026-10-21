//
//  TransactionListView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct TransactionListView: View {
    @StateObject private var viewModel = TransactionListViewModel()
    @State private var editing: Transaction?

    var body: some View {
        ZStack {
            Color(hex: "#000000").ignoresSafeArea()

            VStack(spacing: 0) {
                // Filter bar
                Picker("Filter", selection: $viewModel.filter) {
                    ForEach(TransactionFilter.allCases, id: \.self) {
                        Text($0.rawValue).tag($0)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 12)

                // Search field
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(Color(hex: "#707070"))
                    TextField("Search transactions", text: $viewModel.searchText)
                        .foregroundColor(.white)
                        .autocorrectionDisabled()
                }
                .padding(10)
                .background(Color(hex: "#181818"))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(hex: "#383838"), lineWidth: 1)
                )
                .padding(.horizontal)
                .padding(.bottom, 8)

                if viewModel.isLoading {
                    Spacer()
                    ProgressView()
                        .tint(Color(hex: "#D0D0D0"))
                        .scaleEffect(1.3)
                    Spacer()
                } else if viewModel.filtered.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .font(.system(size: 40))
                            .foregroundColor(Color(hex: "#505050"))
                        Text(viewModel.searchText.isEmpty ? "No Transactions" : "No Results")
                            .font(.headline)
                            .foregroundColor(.white)
                        Text(viewModel.searchText.isEmpty
                             ? "Start by adding a transaction"
                             : "Try a different search")
                            .font(.subheadline)
                            .foregroundColor(Color(hex: "#A8A8A8"))
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(viewModel.filtered) { tx in
                            TransactionRowView(transaction: tx)
                                .contentShape(Rectangle())
                                .onTapGesture { editing = tx }
                                .listRowBackground(Color(hex: "#111111"))
                                .listRowSeparatorTint(Color(hex: "#2A2A2A"))
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        }
                        .onDelete { offsets in
                            Task { await viewModel.delete(at: offsets) }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable { await viewModel.load() }
                }
            }
        }
        .navigationTitle("Transactions")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Color(hex: "#181818"), for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            EditButton()
                .foregroundColor(Color(hex: "#D0D0D0"))
        }
        .alert("Error", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .sheet(item: $editing) { tx in
            EditTransactionView(transaction: tx) { updated in
                await viewModel.update(updated)
            }
        }
        .task { await viewModel.load() }
    }
}

#Preview {
    NavigationStack {
        TransactionListView()
    }
}
