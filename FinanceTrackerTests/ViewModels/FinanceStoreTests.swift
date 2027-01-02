import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

@MainActor
@Suite("FinanceStore")
struct FinanceStoreTests {

    private static let cal = Calendar.current
    private static let thisMonth = cal.date(from: cal.dateComponents([.year, .month], from: .now))!
    private static let lastMonth = cal.date(byAdding: .month, value: -1, to: thisMonth)!
    /// A day inside `month`, away from its edges.
    private static func day(_ n: Int, of month: Date) -> Date {
        cal.date(byAdding: .day, value: n - 1, to: month)!.addingTimeInterval(12 * 3600)
    }

    private func makeStore(_ ctx: ModelContext, accounts: (any AccountRepositoryProtocol)? = nil,
                           budgets: (any BudgetRepositoryProtocol)? = nil) -> FinanceStore {
        makeFinanceStore(ctx, accounts: accounts, budgets: budgets)
    }

    // MARK: - Load

    @Test func loadReadsAccountsByNameAndTransactionsNewestFirst() throws {
        let ctx = ModelContext(try makeContainer())
        let b = Account(name: "B Savings", type: .savings)
        let a = Account(name: "A Checking", type: .checking)
        ctx.insert(b); ctx.insert(a)
        ctx.insert(Transaction(date: Self.day(2, of: Self.thisMonth), amount: 1, payee: "Older", type: .debit, account: a))
        ctx.insert(Transaction(date: Self.day(5, of: Self.thisMonth), amount: 1, payee: "Newer", type: .debit, account: a))
        try ctx.save()
        let store = makeStore(ctx)

        try store.load()

        #expect(store.accounts.map(\.name) == ["A Checking", "B Savings"])
        #expect(store.transactions.map(\.payee) == ["Newer", "Older"])
    }

    @Test func balancesAndNetWorthCountATransferOnBothSides() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking, openingBalance: 1000)
        let card = Account(name: "Visa", type: .creditCard, openingBalance: 0)
        ctx.insert(checking); ctx.insert(card)
        ctx.insert(Transaction(date: .now, amount: 300, payee: "Shop", type: .debit, account: card))
        ctx.insert(Transaction(date: .now, amount: 100, payee: "Pay card", type: .transfer, account: checking, toAccount: card))
        try ctx.save()
        let store = makeStore(ctx)

        try store.load()

        #expect(store.balance(for: checking) == 900)
        #expect(store.balance(for: card) == -200)
        #expect(store.netWorth == 700)
    }

    @Test func dashboardCountsThisMonthWhileBudgetsFollowTheChosenMonth() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        let fun = FinanceTracker.Category(name: "Fun", icon: "star", colorHex: "#00FF00", type: .expense)
        ctx.insert(checking); ctx.insert(food); ctx.insert(fun)
        ctx.insert(Transaction(date: Self.day(3, of: Self.thisMonth), amount: 40, payee: "Grocer", type: .debit, account: checking, category: food))
        ctx.insert(Transaction(date: Self.day(4, of: Self.thisMonth), amount: 10, payee: "Cafe", type: .debit, account: checking))
        ctx.insert(Transaction(date: Self.day(4, of: Self.thisMonth), amount: 500, payee: "Pay", type: .credit, account: checking))
        ctx.insert(Transaction(date: Self.day(3, of: Self.lastMonth), amount: 25, payee: "Old grocer", type: .debit, account: checking, category: food))
        ctx.insert(Budget(monthlyLimit: 200, month: Self.thisMonth, category: food))
        ctx.insert(Budget(monthlyLimit: 80, month: Self.lastMonth, category: food))
        try ctx.save()
        let store = makeStore(ctx)
        store.budgetMonth = Self.lastMonth

        try store.load()

        #expect(store.spendingThisMonth == 50)
        #expect(store.categorySpending.map(\.amount) == [40])
        #expect(store.thisMonthBudgets.map { $0.1.spent } == [40])
        #expect(store.thisMonthBudgets.map { $0.1.limit } == [200])
        #expect(store.budgets.map { $0.1.spent } == [25])
        #expect(store.budgets.map { $0.1.limit } == [80])
        #expect(store.unbudgetedCategories.map(\.name) == ["Fun"])
        #expect(store.recentTransactions.count == 4)
    }

    @Test func aFailedLoadLeavesWhatWasShown() throws {
        let ctx = ModelContext(try makeContainer())
        ctx.insert(Account(name: "Checking", type: .checking))
        try ctx.save()
        let budgets = SwitchableBudgetRepository(SwiftDataBudgetRepository(context: ctx))
        let store = makeStore(ctx, budgets: budgets)
        try store.load()
        ctx.insert(Account(name: "Savings", type: .savings))
        try ctx.save()
        budgets.failFetch = true

        #expect(throws: (any Error).self) { try store.load() }

        #expect(store.accounts.map(\.name) == ["Checking"])
    }

    // MARK: - Transactions list

    @Test func filterBySearchAndAccount() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let savings = Account(name: "Savings", type: .savings)
        ctx.insert(checking); ctx.insert(savings)
        ctx.insert(Transaction(date: .now, amount: 1, payee: "Coffee Bar", type: .debit, account: checking))
        ctx.insert(Transaction(date: .now, amount: 1, payee: "coffee beans", type: .debit, account: savings))
        ctx.insert(Transaction(date: .now, amount: 1, payee: "Rent", type: .debit, account: checking))
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()

        store.searchText = "COFFEE"
        #expect(Set(store.filteredTransactions.map(\.payee)) == ["Coffee Bar", "coffee beans"])
        store.filterAccount = checking
        #expect(store.filteredTransactions.map(\.payee) == ["Coffee Bar"])
    }

    /// Regression (PR #238): a deleted account left selected made the list match nothing.
    @Test func deletingTheFilteredAccountClearsTheFilter() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let savings = Account(name: "Savings", type: .savings)
        ctx.insert(checking); ctx.insert(savings)
        ctx.insert(Transaction(date: .now, amount: 1, payee: "Rent", type: .debit, account: savings))
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()
        store.filterAccount = checking

        try store.delete(checking)

        #expect(store.filterAccount == nil)
        #expect(store.filteredTransactions.map(\.payee) == ["Rent"])
    }

    @Test func reloadKeepsAFilterOnAnAccountThatStillExists() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        ctx.insert(checking)
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()
        store.filterAccount = checking

        try store.addAccount(name: "Savings", type: .savings, currency: "USD", colorHex: "#000000",
                             icon: "banknote", openingBalance: 0)

        #expect(store.filterAccount === checking)
    }

    /// The Accounts list reads per-row balances; a transfer changes two of them while the account
    /// list and net worth stay the same, so the balances themselves must be observed.
    @Test func aTransferTellsTheAccountsListItsBalancesChanged() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let savings = Account(name: "Savings", type: .savings)
        ctx.insert(checking); ctx.insert(savings)
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()
        var changed = false
        withObservationTracking { _ = store.balance(for: checking) } onChange: { changed = true }

        try store.addTransaction(date: .now, amount: 50, payee: "Move", notes: nil, type: .transfer,
                                 account: checking, toAccount: savings, category: nil)

        #expect(changed)
        #expect(store.balance(for: checking) == -50)
    }

    @Test func recentTransactionsAreTheFiveNewest() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        ctx.insert(checking)
        for day in 1...7 {
            ctx.insert(Transaction(date: Self.day(day, of: Self.lastMonth), amount: 1, payee: "Day \(day)",
                                   type: .debit, account: checking))
        }
        try ctx.save()
        let store = makeStore(ctx)

        try store.load()

        #expect(store.recentTransactions.map(\.payee) == ["Day 7", "Day 6", "Day 5", "Day 4", "Day 3"])
    }

    // MARK: - Account detail and budget history

    @Test func accountTransactionsIncludeTransfersIn() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking, openingBalance: 100)
        let savings = Account(name: "Savings", type: .savings)
        ctx.insert(checking); ctx.insert(savings)
        ctx.insert(Transaction(date: Self.day(1, of: Self.thisMonth), amount: 30, payee: "Move", type: .transfer, account: savings, toAccount: checking))
        ctx.insert(Transaction(date: Self.day(2, of: Self.thisMonth), amount: 10, payee: "Coffee", type: .debit, account: checking))
        ctx.insert(Transaction(date: Self.day(2, of: Self.thisMonth), amount: 99, payee: "Other", type: .debit, account: savings))
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()

        #expect(store.transactions(for: checking).map(\.payee) == ["Coffee", "Move"])
        #expect(store.runningBalance(for: checking).map(\.balance) == [100, 130, 120])
    }

    @Test func spendingHistoryIsTwelveMonthsOfThatCategorysDebits() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        let fun = FinanceTracker.Category(name: "Fun", icon: "star", colorHex: "#00FF00", type: .expense)
        ctx.insert(checking); ctx.insert(food); ctx.insert(fun)
        ctx.insert(Transaction(date: Self.day(3, of: Self.lastMonth), amount: 25, payee: "Grocer", type: .debit, account: checking, category: food))
        ctx.insert(Transaction(date: Self.day(4, of: Self.lastMonth), amount: 5, payee: "Refund", type: .credit, account: checking, category: food))
        ctx.insert(Transaction(date: Self.day(4, of: Self.lastMonth), amount: 70, payee: "Cinema", type: .debit, account: checking, category: fun))
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()

        let history = store.spendingHistory(for: food)

        #expect(history.count == 12)
        #expect(history.last?.month == Self.thisMonth)
        #expect(history.map(\.spent) == Array(repeating: 0, count: 10) + [25, 0])
    }

    @Test func spendingHistoryTakesAShorterWindow() throws {
        let ctx = ModelContext(try makeContainer())
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(food)
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()

        let history = store.spendingHistory(for: food, months: 3)

        #expect(history.map(\.month) == [Self.cal.date(byAdding: .month, value: -2, to: Self.thisMonth)!,
                                          Self.lastMonth, Self.thisMonth])
    }

    // MARK: - Adds

    @Test func addsShowUpStraightAway() throws {
        let ctx = ModelContext(try makeContainer())
        let store = makeStore(ctx)

        try store.addAccount(name: "Checking", type: .checking, currency: "USD", colorHex: "#000000",
                             icon: "banknote", openingBalance: 50)
        try store.addCategory(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        let checking = try #require(store.accounts.first)
        let food = try #require(store.categories.first)
        try store.addTransaction(date: .now, amount: 20, payee: "Grocer", notes: nil, type: .debit,
                                 account: checking, toAccount: nil, category: food)
        try store.addBudget(category: food, monthlyLimit: 100)

        #expect(store.balance(for: checking) == 30)
        #expect(store.transactions.map(\.payee) == ["Grocer"])
        #expect(store.budgets.map { $0.1.spent } == [20])
        #expect(store.unbudgetedCategories.isEmpty)
        #expect(store.errorMessage == nil)
    }

    @Test func aSecondBudgetForTheSameMonthIsRefused() throws {
        let ctx = ModelContext(try makeContainer())
        let store = makeStore(ctx)
        try store.addCategory(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        let food = try #require(store.categories.first)
        try store.addBudget(category: food, monthlyLimit: 100)

        #expect(throws: FinanceStore.BudgetError.duplicateBudget) {
            try store.addBudget(category: food, monthlyLimit: 200)
        }
    }

    @Test func nearDuplicateCategoryNamesAreFound() throws {
        let ctx = ModelContext(try makeContainer())
        let store = makeStore(ctx)
        try store.addCategory(name: "Groceries", icon: "cart", colorHex: "#FF0000", type: .expense)

        #expect(store.findNearDuplicateCategory(named: "groceries", type: .expense)?.name == "Groceries")
        #expect(store.findNearDuplicateCategory(named: "groceries", type: .income) == nil)
    }

    // MARK: - Deletes

    @Test func categoryDeleteDropsItsBudgetsEverywhere() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(checking); ctx.insert(food)
        ctx.insert(Transaction(date: .now, amount: 5, payee: "Grocer", type: .debit, account: checking, category: food))
        ctx.insert(Budget(monthlyLimit: 100, month: Self.thisMonth, category: food))
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()

        store.deleteRequest(for: food).perform()

        #expect(store.categories.isEmpty)
        #expect(store.budgets.isEmpty)
        #expect(store.thisMonthBudgets.isEmpty)
        #expect(store.categorySpending.isEmpty)
        #expect(store.transactions.first?.category == nil)
        #expect(store.errorMessage == nil)
    }

    @Test func transactionAndBudgetDeletes() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        let tx = Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: checking)
        let budget = Budget(monthlyLimit: 100, month: Self.thisMonth, category: food)
        ctx.insert(checking); ctx.insert(food); ctx.insert(tx); ctx.insert(budget)
        try ctx.save()
        let store = makeStore(ctx)
        try store.load()

        store.deleteRequest(for: tx).perform()
        store.deleteRequest(for: budget).perform()

        #expect(store.transactions.isEmpty)
        #expect(store.budgets.isEmpty)
        #expect(store.thisMonthBudgets.isEmpty)
        #expect(store.unbudgetedCategories.map(\.name) == ["Food"])
    }

    // MARK: - Saves made elsewhere

    @Test func scheduledReloadsRunOnceForABurst() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        let store = makeStore(ctx, accounts: accounts)
        try store.load()
        let other = ModelContext(container)
        other.insert(Account(name: "Imported", type: .checking))
        try other.save()
        let fetchesBefore = accounts.fetchCount

        store.scheduleReload()
        store.scheduleReload()
        store.scheduleReload()
        for _ in 0..<50 where store.accounts.isEmpty { await Task.yield() }

        #expect(store.accounts.map(\.name) == ["Imported"])
        #expect(accounts.fetchCount == fetchesBefore + 1)
    }

    @Test func onlySavesFromAnotherContextReload() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        let store = makeStore(ctx, accounts: accounts)
        // ContentView's observer, limited to this test's container: other tests save in parallel.
        let saves = NotificationCenter.default.notifications(named: ModelContext.didSave)
            .filter { ($0.object as? ModelContext)?.container === container }
        let listening = Task { await store.reloadOnSaves(saves, skipping: ctx) }
        defer { listening.cancel() }
        for _ in 0..<10 { await Task.yield() }

        try store.addAccount(name: "Checking", type: .checking, currency: "USD", colorHex: "#000000",
                             icon: "banknote", openingBalance: 0)
        let fetchesAfterAdd = accounts.fetchCount
        for _ in 0..<50 { await Task.yield() }
        #expect(accounts.fetchCount == fetchesAfterAdd)

        let other = ModelContext(container)
        other.insert(Account(name: "Imported", type: .checking))
        try other.save()
        for _ in 0..<200 where store.accounts.count < 2 { await Task.yield() }
        #expect(store.accounts.map(\.name) == ["Checking", "Imported"])
    }

    @Test func aFailedReloadAfterAnImportSaveWaitsForTheNextRefreshToSaySo() async throws {
        let ctx = ModelContext(try makeContainer())
        ctx.insert(Account(name: "Checking", type: .checking))
        try ctx.save()
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        let store = makeStore(ctx, accounts: accounts)
        try store.load()
        accounts.failFetch = true
        let fetchesBefore = accounts.fetchCount

        store.scheduleReload()
        for _ in 0..<50 where accounts.fetchCount == fetchesBefore { await Task.yield() }

        #expect(accounts.fetchCount == fetchesBefore + 1)
        #expect(store.errorMessage == nil)
        #expect(store.accounts.map(\.name) == ["Checking"])

        store.refresh()

        #expect(store.errorMessage != nil)
    }

    @Test func aFailedMonthChangeGoesBackToTheMonthShown() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(checking); ctx.insert(food)
        ctx.insert(Transaction(date: Self.day(3, of: Self.thisMonth), amount: 40, payee: "Grocer", type: .debit, account: checking, category: food))
        ctx.insert(Budget(monthlyLimit: 200, month: Self.thisMonth, category: food))
        try ctx.save()
        let budgets = SwitchableBudgetRepository(SwiftDataBudgetRepository(context: ctx))
        let store = makeStore(ctx, budgets: budgets)
        store.budgetMonth = Self.thisMonth
        try store.load()
        budgets.failFetch = true

        store.budgetMonth = Self.lastMonth
        store.refresh()

        #expect(store.errorMessage != nil)
        #expect(store.budgetMonth == Self.thisMonth)
        #expect(store.budgets.map { $0.1.spent } == [40])
        #expect(store.budgets.map { $0.1.limit } == [200])
    }
}

/// FinanceStore over the SwiftData repositories, with any of them swapped for a test double.
@MainActor
func makeFinanceStore(_ ctx: ModelContext, accounts: (any AccountRepositoryProtocol)? = nil,
                      budgets: (any BudgetRepositoryProtocol)? = nil) -> FinanceStore {
    FinanceStore(
        accountRepo: accounts ?? SwiftDataAccountRepository(context: ctx),
        transactionRepo: SwiftDataTransactionRepository(context: ctx),
        categoryRepo: SwiftDataCategoryRepository(context: ctx),
        budgetRepo: budgets ?? SwiftDataBudgetRepository(context: ctx)
    )
}

/// Wraps the real repository; each switch makes one call throw.
final class SwitchableAccountRepository: AccountRepositoryProtocol {
    struct Failed: Error {}
    private let base: SwiftDataAccountRepository
    var failFetch = false
    var failDelete = false
    var fetchCount = 0
    init(_ base: SwiftDataAccountRepository) { self.base = base }
    func fetchAll() throws -> [Account] {
        fetchCount += 1
        if failFetch { throw Failed() }
        return try base.fetchAll()
    }
    func fetch(id: UUID) throws -> Account? { try base.fetch(id: id) }
    func save(_ account: Account) throws {
        try base.save(account)
    }
    func delete(_ account: Account) throws {
        if failDelete { throw Failed() }
        try base.delete(account)
    }
}

final class SwitchableBudgetRepository: BudgetRepositoryProtocol {
    struct Failed: Error {}
    private let base: SwiftDataBudgetRepository
    var failFetch = false
    init(_ base: SwiftDataBudgetRepository) { self.base = base }
    func fetchAll(for month: Date) throws -> [Budget] {
        if failFetch { throw Failed() }
        return try base.fetchAll(for: month)
    }
    func fetch(for category: FinanceTracker.Category, in month: Date) throws -> Budget? {
        try base.fetch(for: category, in: month)
    }
    func save(_ budget: Budget) throws { try base.save(budget) }
    func delete(_ budget: Budget) throws { try base.delete(budget) }
}
