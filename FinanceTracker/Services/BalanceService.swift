import Foundation

struct BalanceDataPoint: Identifiable {
    let id: UUID
    let date: Date
    let balance: Decimal

    init(date: Date, balance: Decimal) {
        self.id = UUID()
        self.date = date
        self.balance = balance
    }
}

/// Balances take the whole transaction list: each transaction counts only for the accounts it touches.
struct BalanceService {
    func balance(for account: Account, transactions: [Transaction]) -> Decimal {
        transactions.reduce(account.openingBalance) { $0 + (change(to: account, from: $1) ?? 0) }
    }

    func runningBalance(for account: Account, transactions: [Transaction]) -> [BalanceDataPoint] {
        let changes = transactions
            .compactMap { tx in change(to: account, from: tx).map { (date: tx.date, amount: $0) } }
            .sorted { $0.date < $1.date }
        guard let first = changes.first else { return [] }
        var running = account.openingBalance
        // Anchor 1 second before the first transaction so chart IDs are always unique
        var points = [BalanceDataPoint(date: first.date.addingTimeInterval(-1), balance: running)]
        for change in changes {
            running += change.amount
            points.append(BalanceDataPoint(date: change.date, balance: running))
        }
        return points
    }

    /// Credit card balances are negative when debt is owed, so adding them lowers net worth:
    /// no special liability case is needed.
    func netWorth(accounts: [Account], transactions: [Transaction]) -> Decimal {
        accounts.reduce(Decimal.zero) { $0 + balance(for: $1, transactions: transactions) }
    }

    /// What `tx` adds to `account`'s balance; nil when it doesn't touch the account.
    private func change(to account: Account, from tx: Transaction) -> Decimal? {
        if tx.account.id == account.id {
            return tx.type == .credit ? tx.amount : -tx.amount
        }
        if tx.type == .transfer, tx.toAccount?.id == account.id {
            return tx.amount
        }
        return nil
    }
}
