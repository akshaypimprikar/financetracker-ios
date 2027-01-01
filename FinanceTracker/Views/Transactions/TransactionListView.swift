import SwiftUI

struct TransactionListView: View {
    @Bindable var store: FinanceStore
    @Bindable var importVM: ImportViewModel
    @State private var isPresentingAdd = false
    @State private var isPresentingImport = false
    @State private var pendingDelete: DeleteRequest?

    var body: some View {
        List {
            if !store.accounts.isEmpty {
                accountFilterPicker
            }

            if store.filteredTransactions.isEmpty {
                ContentUnavailableView(
                    "No Transactions",
                    systemImage: "tray",
                    description: Text(store.searchText.isEmpty
                                      ? "Tap + to add your first transaction"
                                      : "No results for \"\(store.searchText)\"")
                )
            } else {
                DeletableSection(nil, items: store.filteredTransactions,
                                 onDelete: { pendingDelete = store.deleteRequest(for: $0) }) { tx in
                    NavigationLink {
                        TransactionDetailView(transaction: tx)
                    } label: {
                        TransactionRow(transaction: tx)
                    }
                }
            }
        }
        .searchable(text: $store.searchText, prompt: "Search payee")
        .navigationTitle("Transactions")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Import", systemImage: "square.and.arrow.down") {
                    isPresentingImport = true
                }
                .accessibilityIdentifier("import-transactions-button")
                Button("Add", systemImage: "plus") { isPresentingAdd = true }
                    .accessibilityIdentifier("add-transaction-button")
            }
        }
        .sheet(isPresented: $isPresentingAdd) {
            AddTransactionSheet(store: store)
        }
        .sheet(isPresented: $isPresentingImport) {
            ImportSheet(viewModel: importVM)
                .onDisappear { loadTransactions() }
        }
        .onAppear { loadTransactions() }
        .deleteConfirmation($pendingDelete)
    }

    private func loadTransactions() {
        store.refresh()
    }

    private var accountFilterPicker: some View {
        Picker("Account", selection: $store.filterAccount) {
            Text("All accounts").tag(nil as Account?)
            ForEach(store.accounts) { account in
                Text(account.name).tag(account as Account?)
            }
        }
        .pickerStyle(.menu)
    }
}
