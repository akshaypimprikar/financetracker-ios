import SwiftUI
import Charts

struct AccountDetailView: View {
    let account: Account
    let store: FinanceStore

    var body: some View {
        let transactions = store.transactions(for: account)
        let balanceData = store.runningBalance(for: account)
        List {
            Section {
                HStack {
                    Text("Balance")
                    Spacer()
                    Text(store.balance(for: account),
                         format: .currency(code: account.currency))
                    .bold()
                }
                HStack {
                    Text("Type")
                    Spacer()
                    Text(account.type.displayName)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Currency")
                    Spacer()
                    Text(account.currency)
                        .foregroundStyle(.secondary)
                }
            }

            if !balanceData.isEmpty {
                Section("Balance History") {
                    Chart(balanceData) { point in
                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Balance", NSDecimalNumber(decimal: point.balance).doubleValue)
                        )
                        .foregroundStyle(Theme.Charts.balanceLine)
                        .lineStyle(StrokeStyle(lineWidth: Theme.Charts.lineStrokeWidth))
                        AreaMark(
                            x: .value("Date", point.date),
                            y: .value("Balance", NSDecimalNumber(decimal: point.balance).doubleValue)
                        )
                        .foregroundStyle(Theme.Charts.balanceAreaFill)
                    }
                    .frame(minHeight: Theme.Charts.minHeight)
                    .padding(.horizontal, Theme.Spacing.cardPadding)
                }
            }

            if transactions.isEmpty {
                Section("Transactions") {
                    Text("No transactions yet")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("Transactions") {
                    ForEach(transactions) { tx in
                        // A row SwiftUI keeps alive can redraw after its transaction is deleted.
                        if !tx.isRemovedFromStore {
                            HStack {
                                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                                    Text(tx.payee)
                                    Text(tx.date,
                                         format: .dateTime.month(.abbreviated).day().year())
                                        .font(Theme.Typography.rowSubtitle)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(tx.amount,
                                     format: .currency(code: account.currency))
                                .foregroundStyle(tx.type == .credit ? Theme.Colors.positive : .primary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(account.name)
    }
}
