import Foundation
import Observation

@Observable
final class AccountViewModel: ShowsErrors {
    var errorMessage: String?
    private(set) var accounts: [Account] = []

    /// Runs after a delete is saved. Deleting an account deletes its transactions, so other
    /// view models must reload before their lists use the deleted ones again.
    @ObservationIgnored var onAccountDeleted: (() -> Void)?

    var currency: String {
        accounts.first?.currency ?? "USD"
    }

    private let accountRepo: any AccountRepositoryProtocol
    private let transactionRepo: any TransactionRepositoryProtocol
    private let balanceService: BalanceService
    private let netWorthService: NetWorthService

    init(
        accountRepo: any AccountRepositoryProtocol,
        transactionRepo: any TransactionRepositoryProtocol,
        balanceService: BalanceService = BalanceService(),
        netWorthService: NetWorthService = NetWorthService()
    ) {
        self.accountRepo = accountRepo
        self.transactionRepo = transactionRepo
        self.balanceService = balanceService
        self.netWorthService = netWorthService
    }

    func load() throws {
        accounts = try accountRepo.fetchAll()
    }

    func balance(for account: Account) -> Decimal {
        let txs = (try? transactionRepo.fetch(for: account)) ?? []
        return balanceService.balance(for: account, transactions: txs)
    }

    func transactions(for account: Account) -> [Transaction] {
        (try? transactionRepo.fetch(for: account)) ?? []
    }

    func runningBalanceData(for account: Account) -> [BalanceDataPoint] {
        let txs = (try? transactionRepo.fetch(for: account)) ?? []
        return balanceService.runningBalance(for: account, transactions: txs)
    }

    func netWorth() -> Decimal {
        let pairs = accounts.map { ($0, (try? transactionRepo.fetch(for: $0)) ?? []) }
        return netWorthService.netWorth(accounts: pairs, balanceService: balanceService)
    }

    func addAccount(
        name: String,
        type: AccountType,
        currency: String,
        colorHex: String,
        icon: String,
        openingBalance: Decimal
    ) throws {
        let account = Account(name: name, type: type, currency: currency,
                              colorHex: colorHex, icon: icon,
                              openingBalance: openingBalance)
        try accountRepo.save(account)
        refreshAfterSave { accounts = try accountRepo.fetchAll() }
    }

    /// Counts only the transactions deleted with the account: a transfer into it
    /// belongs to the other account and stays.
    func deleteRequest(for account: Account) -> DeleteRequest {
        let count = account.transactions.count
        return DeleteRequest(
            title: "Delete “\(account.name)”?",
            message: count == 0
                ? "This can't be undone."
                : "Its \(count) \(count == 1 ? "transaction" : "transactions") will be deleted too. This can't be undone.",
            perform: { [self] in attempt("Couldn't delete the account.") { try delete(account) } }
        )
    }

    func delete(_ account: Account) throws {
        try accountRepo.delete(account)
        // The delete is saved: other view models must reload even if the re-fetch throws.
        defer { onAccountDeleted?() }
        // If the re-fetch fails, drop the deleted row by identity: reading a removed model traps.
        if !refreshAfterSave({ accounts = try accountRepo.fetchAll() }) {
            accounts.removeAll { $0 === account }
        }
    }
}
