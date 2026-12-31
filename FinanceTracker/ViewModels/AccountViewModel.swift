import Foundation
import Observation

@Observable
final class AccountViewModel {
    private(set) var accounts: [Account] = []

    /// Runs after a delete is saved. Deleting an account deletes its transactions, so other
    /// view models must reload before their lists use the deleted ones again.
    @ObservationIgnored var onAccountDeleted: (() -> Void)?

    var currency: String {
        accounts.first(where: { !$0.isArchived })?.currency ?? "USD"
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
        accounts = try accountRepo.fetchAll()
    }

    func delete(_ account: Account) throws {
        try accountRepo.delete(account)
        // The delete is saved: other view models must reload even if the re-fetch throws.
        defer { onAccountDeleted?() }
        accounts = try accountRepo.fetchAll()
    }

    func archive(_ account: Account) throws {
        account.isArchived = true
        try accountRepo.save(account)
        accounts = try accountRepo.fetchAll()
    }
}
