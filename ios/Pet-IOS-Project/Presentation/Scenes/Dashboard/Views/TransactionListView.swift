import SwiftUI

struct TransactionListView: View {
    @StateObject private var viewModel = TransactionListViewModel()
    @State private var editing: Transaction?

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // Filter bar
                Picker("Filter", selection: $viewModel.filter) {
                    ForEach(TransactionFilter.allCases, id: \.self) {
                        Text($0.rawValue.localized).tag($0)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 12)

                // Search field
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(Color.appTextTertiary)
                    TextField("Search transactions", text: $viewModel.searchText)
                        .foregroundColor(.white)
                        .autocorrectionDisabled()
                }
                .padding(10)
                .background(Color.appSurface)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.appBorder, lineWidth: 1)
                )
                .padding(.horizontal)
                .padding(.bottom, 8)

                if viewModel.isLoading {
                    Spacer()
                    ProgressView()
                        .tint(Color.appAccent)
                        .scaleEffect(1.3)
                    Spacer()
                } else if let loadError = viewModel.loadError {
                    Spacer()
                    ErrorStateView(message: loadError) { await viewModel.load() }
                    Spacer()
                } else if viewModel.filtered.isEmpty {
                    // ScrollView so pull-to-refresh also works on an empty list.
                    ScrollView {
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .font(.system(size: 40))
                            .foregroundColor(Color.appIconMuted)
                        Text(viewModel.searchText.isEmpty ? "No Transactions" : "No Results")
                            .font(.headline)
                            .foregroundColor(.white)
                        Text(viewModel.searchText.isEmpty
                             ? "Start by adding a transaction"
                             : "Try a different search")
                            .font(.subheadline)
                            .foregroundColor(Color.appTextSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                    }
                    .refreshableLoad { await viewModel.load() }
                } else {
                    List {
                        ForEach(viewModel.filtered) { tx in
                            TransactionRowView(transaction: tx)
                                .contentShape(Rectangle())
                                .onTapGesture { editing = tx }
                                .task { await viewModel.loadMoreIfNeeded(current: tx) }
                                .listRowBackground(Color.appSurface)
                                .listRowSeparatorTint(Color.appBorder)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        }
                        .onDelete { offsets in
                            viewModel.requestDelete(at: offsets)   // confirm first
                        }
                        if viewModel.isLoadingMore {
                            HStack { Spacer(); ProgressView().tint(Color.appAccent); Spacer() }
                                .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshableLoad { await viewModel.load() }
                }
            }
        }
        .navigationTitle("Transactions")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            EditButton()
                .foregroundColor(Color.appAccent)
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .confirmationDialog(
            "Delete this transaction?",
            isPresented: Binding(get: { viewModel.pendingDelete != nil },
                                 set: { if !$0 { viewModel.pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: viewModel.pendingDelete
        ) { tx in
            // Uses the presented row: dismissing the dialog clears `pendingDelete` before the
            // Task runs, so reading it there silently deleted nothing.
            Button("Delete", role: .destructive) { Task { await viewModel.confirmDelete(tx) } }
            Button("Cancel", role: .cancel) { viewModel.pendingDelete = nil }
        } message: { tx in
            Text(String(format: "delete_transaction_message_format".localized,
                        tx.displayTitle,
                        Money(amount: tx.spentAmount, currency: tx.amount.currency).formatted))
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
