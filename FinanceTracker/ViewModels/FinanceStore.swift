import Foundation
import Observation

/// A delete waiting for the user to confirm with `.deleteConfirmation`. The text is built
/// when the user taps Delete, so the alert never reads a model that is already gone.
struct DeleteRequest {
    let title: String
    let message: String
    let perform: () -> Void
}

struct CategorySpending: Identifiable {
    var id: UUID { category.id }
    let category: Category
    let amount: Decimal
}

/// Everything the tabs show, read from the repositories in one `load()`. Its own writes reload
/// right away; a save made in another context (the CSV import actor) reaches `reloadOnSaves`.
@Observable
final class FinanceStore {
    /// A failed load, a failed delete, or a saved change that couldn't be re-read. One alert shows it.
    var errorMessage: String?

    private(set) var accounts: [Account] = []
    /// Newest first.
    private(set) var transactions: [Transaction] = []
    private(set) var categories: [Category] = []
    private(set) var netWorth: Decimal = 0

    // Dashboard: this calendar month.
    private(set) var spendingThisMonth: Decimal = 0
    private(set) var categorySpending: [CategorySpending] = []
    private(set) var thisMonthBudgets: [(Budget, BudgetProgress)] = []
    var recentTransactions: [Transaction] { Array(transactions.prefix(5)) }

    // Budgets tab: the month the user picked.
    var budgetMonth: Date = FinanceStore.startOfMonth(.now)
    private(set) var budgets: [(Budget, BudgetProgress)] = []
    private(set) var unbudgetedCategories: [Category] = []

    // Transactions tab filter.
    var searchText = ""
    var filterAccount: Account?

    /// Runs after every saved write, even when the re-read fails: the import screen keeps its own
    /// account and category lists.
    @ObservationIgnored var onChange: (() -> Void)?

    var currency: String { accounts.first?.currency ?? "USD" }
    var budgetCurrency: String { Locale.current.currency?.identifier ?? "USD" }

    private var balances: [UUID: Decimal] = [:]
    @ObservationIgnored private var fetched = Fetched()
    @ObservationIgnored private var pendingReload: Task<Void, Never>?

    private let accountRepo: any AccountRepositoryProtocol
    private let transactionRepo: any TransactionRepositoryProtocol
    private let categoryRepo: any CategoryRepositoryProtocol
    private let budgetRepo: any BudgetRepositoryProtocol
    private let balanceService: BalanceService
    private let budgetCalc: BudgetCalculationService

    init(
        accountRepo: any AccountRepositoryProtocol,
        transactionRepo: any TransactionRepositoryProtocol,
        categoryRepo: any CategoryRepositoryProtocol,
        budgetRepo: any BudgetRepositoryProtocol,
        balanceService: BalanceService = BalanceService(),
        budgetCalc: BudgetCalculationService = BudgetCalculationService()
    ) {
        self.accountRepo = accountRepo
        self.transactionRepo = transactionRepo
        self.categoryRepo = categoryRepo
        self.budgetRepo = budgetRepo
        self.balanceService = balanceService
        self.budgetCalc = budgetCalc
    }

    // MARK: - Loading

    /// What the repositories returned; everything published is derived from it.
    private struct Fetched {
        /// The Budgets tab month `budgets` was fetched for.
        var budgetMonth: Date = FinanceStore.startOfMonth(.now)
        var accounts: [Account] = []
        var transactions: [Transaction] = []
        var categories: [Category] = []
        var budgets: [Budget] = []
        var thisMonthBudgets: [Budget] = []
    }

    /// Fetches everything first, then publishes: a fetch that throws changes nothing shown.
    func load() throws {
        let next = Fetched(
            budgetMonth: budgetMonth,
            accounts: try accountRepo.fetchAll(),
            transactions: try transactionRepo.fetchAll(),
            categories: try categoryRepo.fetchAll(),
            budgets: try budgetRepo.fetchAll(for: budgetMonth),
            thisMonthBudgets: try budgetRepo.fetchAll(for: .now)
        )
        publish(next)
    }

    /// Loads and reports a failure instead of throwing. After a saved change, a failed re-read
    /// must not read as a failed save: that invites a retry that stores the change twice.
    func refresh(afterSave: Bool = false) {
        guard !reload() else { return }
        errorMessage = afterSave
            ? "Your change was saved, but this screen couldn't be refreshed. Switch tabs to see it."
            : "Couldn't load your data."
    }

    /// Loads; if that fails, keeps showing what was loaded last. Returns whether the load worked.
    private func reload() -> Bool {
        do {
            try load()
            return true
        } catch {
            // The month picker goes back to the month whose budgets are still shown.
            if budgetMonth != fetched.budgetMonth { budgetMonth = fetched.budgetMonth }
            // Lists may still hold models the saved change removed; reading one traps.
            publish(withoutRemoved(fetched))
            return false
        }
    }

    /// Hands the pending message to the caller and clears it. A sheet opened over another sheet
    /// takes it in the same action as its save, so its presenter shows it: the tab-root alert would
    /// close both sheets on iOS 26.4 and never show.
    func takeErrorMessage() -> String? {
        defer { errorMessage = nil }
        return errorMessage
    }

    /// Reloads after each save in `saves` made by a context other than `own`: the store's own
    /// writes, all made in `own`, reload already.
    func reloadOnSaves(_ saves: some AsyncSequence<Notification, Never>, skipping own: AnyObject) async {
        for await save in saves where (save.object as AnyObject?) !== own {
            scheduleReload()
        }
    }

    /// For saves made in another context. Saves that arrive before the reload runs share it; an
    /// import, whose chunks save with work in between, usually reloads once per chunk.
    /// A failure isn't shown: those saves come from an import, and the tab-root alert would close
    /// ImportSheet, which cancels the import. Closing the sheet refreshes and reports it then.
    func scheduleReload() {
        guard pendingReload == nil else { return }
        pendingReload = Task { [weak self] in
            await Task.yield()
            self?.pendingReload = nil
            _ = self?.reload()
        }
    }

    private func withoutRemoved(_ f: Fetched) -> Fetched {
        Fetched(
            budgetMonth: f.budgetMonth,
            accounts: f.accounts.filter { !$0.isRemovedFromStore },
            transactions: f.transactions.filter { !$0.isRemovedFromStore },
            categories: f.categories.filter { !$0.isRemovedFromStore },
            budgets: f.budgets.filter { !$0.isRemovedFromStore },
            thisMonthBudgets: f.thisMonthBudgets.filter { !$0.isRemovedFromStore }
        )
    }

    private func publish(_ f: Fetched) {
        fetched = f
        accounts = f.accounts
        transactions = f.transactions
        categories = f.categories
        // An account deleted elsewhere would leave the filter matching nothing.
        if let selected = filterAccount, !f.accounts.contains(where: { $0 === selected }) { filterAccount = nil }

        balances = Dictionary(uniqueKeysWithValues: f.accounts.map {
            ($0.id, balanceService.balance(for: $0, transactions: f.transactions))
        })
        netWorth = balanceService.netWorth(accounts: f.accounts, transactions: f.transactions)

        let thisMonth = Self.monthRange(.now)
        let thisMonthDebits = f.transactions.filter { $0.type == .debit && thisMonth.contains($0.date) }
        spendingThisMonth = budgetCalc.totalSpent(transactions: thisMonthDebits)
        categorySpending = Dictionary(grouping: thisMonthDebits.filter { $0.category != nil }) { $0.category!.id }
            .values.map { CategorySpending(category: $0[0].category!, amount: budgetCalc.totalSpent(transactions: $0)) }
        thisMonthBudgets = progress(of: f.thisMonthBudgets, in: thisMonth, transactions: f.transactions)

        budgets = progress(of: f.budgets, in: Self.monthRange(f.budgetMonth), transactions: f.transactions)
        let budgetedIDs = Set(f.budgets.map(\.category.id))
        unbudgetedCategories = f.categories.filter { !budgetedIDs.contains($0.id) }
    }

    private func progress(of budgets: [Budget], in month: Range<Date>,
                          transactions: [Transaction]) -> [(Budget, BudgetProgress)] {
        budgets.map { budget in
            let spent = transactions.filter { $0.category?.id == budget.category.id && month.contains($0.date) }
            return (budget, budgetCalc.progress(budget: budget, transactions: spent))
        }
    }

    // MARK: - Reading

    var filteredTransactions: [Transaction] {
        let accountID = filterAccount?.id
        return transactions.filter {
            (searchText.isEmpty || $0.payee.localizedCaseInsensitiveContains(searchText))
                && (accountID == nil || $0.account.id == accountID)
        }
    }

    func balance(for account: Account) -> Decimal {
        balances[account.id] ?? account.openingBalance
    }

    /// Newest first, transfers into the account included.
    func transactions(for account: Account) -> [Transaction] {
        transactions.filter { $0.account.id == account.id || $0.toAccount?.id == account.id }
    }

    func runningBalance(for account: Account) -> [BalanceDataPoint] {
        balanceService.runningBalance(for: account, transactions: transactions)
    }

    /// Debits in `category` for each of the `months` months ending with the chosen budget month, oldest first.
    func spendingHistory(for category: Category, months: Int = 12) -> [MonthlySpendingPoint] {
        let mine = transactions.filter { $0.category?.id == category.id }
        return (0..<months).reversed().compactMap { offset in
            guard let month = Calendar.current.date(byAdding: .month, value: -offset, to: Self.startOfMonth(budgetMonth)) else {
                return nil
            }
            let range = Self.monthRange(month)
            return MonthlySpendingPoint(month: month, spent: budgetCalc.totalSpent(transactions: mine.filter { range.contains($0.date) }))
        }
    }

    func findNearDuplicateCategory(named name: String, type: CategoryType) -> Category? {
        categories.first { CategoryNameMatching.isNearDuplicate($0.name, $0.type, name, type) }
    }

    // MARK: - Adding

    enum BudgetError: Error {
        case duplicateBudget
    }

    /// Each add throws only when the save fails. A saved add whose re-read fails reports it
    /// on `errorMessage` and returns, so the sheet closes.
    func addAccount(name: String, type: AccountType, currency: String, colorHex: String,
                    icon: String, openingBalance: Decimal) throws {
        let account = Account(name: name, type: type, currency: currency, colorHex: colorHex,
                              icon: icon, openingBalance: openingBalance)
        try write { try accountRepo.save(account) }
    }

    func addTransaction(date: Date, amount: Decimal, payee: String, notes: String?, type: TransactionType,
                        account: Account, toAccount: Account?, category: Category?) throws {
        let transaction = Transaction(date: date, amount: amount, payee: payee, notes: notes, type: type,
                                      account: account, toAccount: toAccount, category: category)
        try write { try transactionRepo.save(transaction) }
    }

    func addCategory(name: String, icon: String, colorHex: String, type: CategoryType) throws {
        let category = Category(name: name, icon: icon, colorHex: colorHex, type: type)
        try write { try categoryRepo.save(category) }
    }

    /// Adds a budget for the chosen budget month.
    func addBudget(category: Category, monthlyLimit: Decimal) throws {
        let month = Self.startOfMonth(budgetMonth)
        if try budgetRepo.fetch(for: category, in: month) != nil {
            throw BudgetError.duplicateBudget
        }
        let budget = Budget(monthlyLimit: monthlyLimit, month: month, category: category)
        try write { try budgetRepo.save(budget) }
    }

    // MARK: - Deleting

    /// Counts only the transactions deleted with the account, from the loaded list: a transfer
    /// into it belongs to the other account and stays, and `account.transactions` can miss rows
    /// the import saved in its own context.
    func deleteRequest(for account: Account) -> DeleteRequest {
        let count = transactions.count { $0.account.id == account.id }
        return DeleteRequest(
            title: "Delete “\(account.name)”?",
            message: count == 0
                ? "This can't be undone."
                : "Its \(count) \(count == 1 ? "transaction" : "transactions") will be deleted too. This can't be undone.",
            perform: { [self] in attempt("Couldn't delete the account.") { try delete(account) } }
        )
    }

    func deleteRequest(for transaction: Transaction) -> DeleteRequest {
        DeleteRequest(
            title: "Delete “\(transaction.payee)”?",
            message: "This can't be undone.",
            perform: { [self] in attempt("Couldn't delete the transaction.") { try delete(transaction) } }
        )
    }

    func deleteRequest(for budget: Budget) -> DeleteRequest {
        DeleteRequest(
            title: "Delete the \(budget.category.name) budget?",
            message: "Your transactions stay as they are.",
            perform: { [self] in attempt("Couldn't delete the budget.") { try delete(budget) } }
        )
    }

    /// Deleting a category cascades to its budgets and clears it from its transactions.
    func deleteRequest(for category: Category) -> DeleteRequest {
        DeleteRequest(
            title: "Delete “\(category.name)”?",
            message: "Its budgets will be deleted, and its transactions will become uncategorized. This can't be undone.",
            perform: { [self] in attempt("Couldn't delete the category.") { try delete(category) } }
        )
    }

    func delete(_ account: Account) throws { try write { try accountRepo.delete(account) } }
    func delete(_ transaction: Transaction) throws { try write { try transactionRepo.delete(transaction) } }
    func delete(_ budget: Budget) throws { try write { try budgetRepo.delete(budget) } }
    func delete(_ category: Category) throws { try write { try categoryRepo.delete(category) } }

    /// Runs one save or delete, then re-reads everything. Throws only when `change` throws.
    private func write(_ change: () throws -> Void) throws {
        // Once the change is saved, the import screen must hear of it even if the re-read fails.
        var saved = false
        defer { if saved { onChange?() } }
        try change()
        saved = true
        refresh(afterSave: true)
    }

    /// Runs `work`. If it throws, shows `message` instead of dropping the error.
    private func attempt(_ message: String, _ work: () throws -> Void) {
        do {
            try work()
        } catch {
            errorMessage = message
        }
    }

    // MARK: - Months

    static func startOfMonth(_ date: Date) -> Date {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }

    /// From the first instant of `date`'s month up to, not including, the next month's.
    static func monthRange(_ date: Date) -> Range<Date> {
        let start = startOfMonth(date)
        let end = Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start
        return start..<end
    }
}
