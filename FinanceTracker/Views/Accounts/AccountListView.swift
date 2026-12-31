import SwiftUI

struct AccountListView: View {
    @Bindable var viewModel: AccountViewModel
    @State private var isPresentingAdd = false

    private var assets: [Account] {
        viewModel.accounts.filter { !$0.type.isLiability }
    }
    private var liabilities: [Account] {
        viewModel.accounts.filter { $0.type.isLiability }
    }

    var body: some View {
        let netWorth = viewModel.netWorth()
        List {
            if assets.isEmpty && liabilities.isEmpty {
                ContentUnavailableView(
                    "No Accounts Yet",
                    systemImage: "building.columns",
                    description: Text("Tap + to add your first account.")
                )
            } else {
                Section {
                    HStack {
                        Text("Net Worth")
                        Spacer()
                        Text(netWorth, format: .currency(code: viewModel.currency))
                            .bold()
                            .foregroundStyle(netWorth >= 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.Colors.destructive))
                            .accessibilityIdentifier("accounts-net-worth")
                    }
                }

                if !assets.isEmpty {
                    Section("Assets") {
                        ForEach(assets) { account in
                            NavigationLink {
                                AccountDetailView(account: account, viewModel: viewModel)
                            } label: {
                                AccountRow(account: account,
                                           balance: viewModel.balance(for: account))
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                viewModel.attempt("Couldn't delete the account.") {
                                    try viewModel.delete(assets[index])
                                }
                            }
                        }
                    }
                }

                if !liabilities.isEmpty {
                    Section("Liabilities") {
                        ForEach(liabilities) { account in
                            NavigationLink {
                                AccountDetailView(account: account, viewModel: viewModel)
                            } label: {
                                AccountRow(account: account,
                                           balance: viewModel.balance(for: account))
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                viewModel.attempt("Couldn't delete the account.") {
                                    try viewModel.delete(liabilities[index])
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Accounts")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add", systemImage: "plus") { isPresentingAdd = true }
                    .accessibilityIdentifier("add-account-button")
            }
        }
        .sheet(isPresented: $isPresentingAdd) {
            AddAccountSheet(viewModel: viewModel)
        }
        .onAppear {
            viewModel.attempt("Couldn't load your accounts.") { try viewModel.load() }
        }
        .errorAlert($viewModel.errorMessage)
    }
}

struct AccountRow: View {
    let account: Account
    let balance: Decimal

    var body: some View {
        HStack(spacing: Theme.Spacing.elementSpacing) {
            Image(systemName: account.icon)
                .foregroundStyle(Color(hex: account.colorHex) ?? Theme.Colors.primaryInteractive)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                Text(account.name)
                Text(account.type.displayName)
                    .font(Theme.Typography.rowSubtitle)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(balance, format: .currency(code: account.currency))
                .bold()
                .foregroundStyle(balance >= 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.Colors.destructive))
        }
    }
}
