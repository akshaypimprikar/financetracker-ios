import SwiftUI

struct AccountListView: View {
    let store: FinanceStore
    @State private var isPresentingAdd = false
    @State private var pendingDelete: DeleteRequest?

    private var assets: [Account] {
        store.accounts.filter { !$0.type.isLiability }
    }
    private var liabilities: [Account] {
        store.accounts.filter { $0.type.isLiability }
    }

    var body: some View {
        let netWorth = store.netWorth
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
                        Text(netWorth, format: .currency(code: store.currency))
                            .bold()
                            .foregroundStyle(netWorth >= 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.Colors.destructive))
                            .accessibilityIdentifier("accounts-net-worth")
                    }
                }

                DeletableSection("Assets", items: assets, onDelete: confirmDelete) { account in
                    accountLink(account)
                }
                DeletableSection("Liabilities", items: liabilities, onDelete: confirmDelete) { account in
                    accountLink(account)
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
            AddAccountSheet(store: store)
        }
        .onAppear { store.refresh() }
        .deleteConfirmation($pendingDelete)
    }

    private func confirmDelete(_ account: Account) {
        pendingDelete = store.deleteRequest(for: account)
    }

    private func accountLink(_ account: Account) -> some View {
        NavigationLink {
            AccountDetailView(account: account, store: store)
        } label: {
            AccountRow(account: account, balance: store.balance(for: account))
        }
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
