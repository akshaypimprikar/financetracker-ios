import SwiftUI
import SwiftData

struct TransactionListView: View {
    @Bindable var viewModel: TransactionViewModel
    @Bindable var importVM: ImportViewModel
    @State private var isPresentingAdd = false
    @State private var isPresentingImport = false
    @State private var pendingDelete: DeleteRequest?

    var body: some View {
        List {
            if !viewModel.accounts.isEmpty {
                accountFilterPicker
            }

            if viewModel.filteredTransactions.isEmpty {
                ContentUnavailableView(
                    "No Transactions",
                    systemImage: "tray",
                    description: Text(viewModel.searchText.isEmpty
                                      ? "Tap + to add your first transaction"
                                      : "No results for \"\(viewModel.searchText)\"")
                )
            } else {
                DeletableSection(nil, items: viewModel.filteredTransactions,
                                 onDelete: { pendingDelete = viewModel.deleteRequest(for: $0) }) { tx in
                    NavigationLink {
                        TransactionDetailView(transaction: tx)
                    } label: {
                        TransactionRow(transaction: tx)
                    }
                }
            }
        }
        .searchable(text: $viewModel.searchText, prompt: "Search payee")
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
            AddTransactionSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $isPresentingImport) {
            ImportSheet(viewModel: importVM)
                .onDisappear { loadTransactions() }
        }
        .onAppear { loadTransactions() }
        .deleteConfirmation($pendingDelete)
        .errorAlert($viewModel.errorMessage)
    }

    private func loadTransactions() {
        viewModel.attempt("Couldn't load your transactions.") { try viewModel.load() }
    }

    private var accountFilterPicker: some View {
        Picker("Account", selection: $viewModel.selectedAccount) {
            Text("All accounts").tag(nil as Account?)
            ForEach(viewModel.accounts) { account in
                Text(account.name).tag(account as Account?)
            }
        }
        .pickerStyle(.menu)
    }
}
