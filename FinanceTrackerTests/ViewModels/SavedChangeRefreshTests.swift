import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

/// A change that is saved stays reported as saved, even when re-reading afterwards fails: an Add
/// sheet left open with "Couldn't save" invites a retry that stores it twice. Nothing removed by
/// the change may stay in a list, and the import screen hears of every saved write.
@MainActor
@Suite("Saved changes and the refresh after them")
struct SavedChangeRefreshTests {

    private let refreshFailed = "Your change was saved, but this screen couldn't be refreshed. Switch tabs to see it."

    @Test func aFailedRefreshSaysSoOnce() throws {
        let ctx = ModelContext(try makeContainer())
        let budgets = SwitchableBudgetRepository(SwiftDataBudgetRepository(context: ctx))
        budgets.failFetch = true
        let store = makeFinanceStore(ctx, budgets: budgets)

        store.refresh()

        #expect(store.errorMessage == "Couldn't load your data.")
    }

    /// Regression (PR #238, #239): a delete that is saved stays reported as saved when the re-read
    /// fails, and nothing removed with it stays in a list.
    @Test func aDeleteWhoseRefreshFailsSaysSavedAndDropsEverythingRemoved() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(checking); ctx.insert(food)
        ctx.insert(Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: checking, category: food))
        try ctx.save()
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        let store = makeFinanceStore(ctx, accounts: accounts)
        try store.load()
        store.filterAccount = checking
        accounts.failFetch = true

        store.deleteRequest(for: checking).perform()

        #expect(store.errorMessage == refreshFailed)
        #expect(store.accounts.isEmpty)
        #expect(store.transactions.isEmpty)
        #expect(store.categorySpending.isEmpty)
        #expect(store.filterAccount == nil)
    }

    @Test func aCategoryDeleteWhoseRefreshFailsDropsItsBudgets() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(checking); ctx.insert(food)
        ctx.insert(Transaction(date: .now, amount: 5, payee: "Grocer", type: .debit, account: checking, category: food))
        ctx.insert(Budget(monthlyLimit: 100, month: FinanceStore.startOfMonth(.now), category: food))
        try ctx.save()
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        let store = makeFinanceStore(ctx, accounts: accounts)
        try store.load()
        accounts.failFetch = true

        store.deleteRequest(for: food).perform()

        #expect(store.errorMessage == refreshFailed)
        #expect(store.categories.isEmpty)
        #expect(store.budgets.isEmpty)
        #expect(store.thisMonthBudgets.isEmpty)
        #expect(store.categorySpending.isEmpty)
        #expect(store.transactions.map(\.payee) == ["Grocer"])
    }

    @Test func anAddWhoseRefreshFailsDoesNotThrow() throws {
        let ctx = ModelContext(try makeContainer())
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        accounts.failFetch = true
        let store = makeFinanceStore(ctx, accounts: accounts)

        try store.addAccount(name: "Checking", type: .checking, currency: "USD", colorHex: "#000000",
                             icon: "banknote", openingBalance: 0)

        #expect(store.errorMessage == refreshFailed)
        #expect(try SwiftDataAccountRepository(context: ctx).fetchAll().map(\.name) == ["Checking"])
    }

    /// A sheet opened over another sheet takes the message for its presenter to show: the tab-root
    /// alert would close both sheets (iOS 26.4) and the message would never show.
    @Test func aSheetCanTakeTheMessageBeforeTheRootAlertShowsIt() throws {
        let ctx = ModelContext(try makeContainer())
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        let store = makeFinanceStore(ctx, accounts: accounts)
        #expect(store.takeErrorMessage() == nil)
        accounts.failFetch = true

        try store.addCategory(name: "Food", icon: "fork.knife", colorHex: "#888888", type: .expense)

        #expect(store.takeErrorMessage() == refreshFailed)
        #expect(store.errorMessage == nil)
    }

    @Test func everyWriteTellsTheImportScreenEvenWhenTheRefreshFails() throws {
        let ctx = ModelContext(try makeContainer())
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        let store = makeFinanceStore(ctx, accounts: accounts)
        var calls = 0
        store.onChange = { calls += 1 }

        try store.addAccount(name: "Checking", type: .checking, currency: "USD", colorHex: "#000000",
                             icon: "banknote", openingBalance: 0)
        accounts.failFetch = true
        store.deleteRequest(for: try #require(store.accounts.first)).perform()

        #expect(calls == 2)
    }
}
