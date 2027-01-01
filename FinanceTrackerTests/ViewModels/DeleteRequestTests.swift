import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

/// What each delete alert says, and what its Delete button does, for FinanceStore's requests.
@MainActor
@Suite("DeleteRequest")
struct DeleteRequestTests {

    /// The count comes from the store's list: `account.transactions` on the main context stays
    /// empty after a CSV import saved on the import actor's context.
    @Test func accountDeleteCountsTransactionsSavedByAnotherContext() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let checking = Account(name: "Checking", type: .checking)
        let savings = Account(name: "Savings", type: .savings)
        ctx.insert(checking); ctx.insert(savings)
        try ctx.save()
        let store = makeFinanceStore(ctx)
        try store.load()
        let other = ModelContext(container)
        let otherChecking = try #require(try other.fetch(FetchDescriptor<Account>()).first { $0.name == "Checking" })
        let otherSavings = try #require(try other.fetch(FetchDescriptor<Account>()).first { $0.name == "Savings" })
        other.insert(Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: otherChecking))
        other.insert(Transaction(date: .now, amount: 9, payee: "Lunch", type: .debit, account: otherChecking))
        // A transfer into Checking belongs to Savings and stays when Checking is deleted.
        other.insert(Transaction(date: .now, amount: 100, payee: "Move", type: .transfer,
                                 account: otherSavings, toAccount: otherChecking))
        try other.save()
        try store.load()

        let request = store.deleteRequest(for: checking)

        #expect(request.title == "Delete “Checking”?")
        #expect(request.message == "Its 2 transactions will be deleted too. This can't be undone.")
        request.perform()
        #expect(store.accounts.map(\.name) == ["Savings"])
        #expect(store.transactions.map(\.payee) == ["Move"])
        #expect(store.errorMessage == nil)
    }

    @Test func deleteTextForOneOrNoTransactions() throws {
        let ctx = ModelContext(try makeContainer())
        let one = Account(name: "One", type: .checking)
        let none = Account(name: "None", type: .cash)
        ctx.insert(one); ctx.insert(none)
        ctx.insert(Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: one))
        try ctx.save()
        let store = makeFinanceStore(ctx)
        try store.load()

        #expect(store.deleteRequest(for: one).message == "Its 1 transaction will be deleted too. This can't be undone.")
        #expect(store.deleteRequest(for: none).message == "This can't be undone.")
    }

    @Test func deleteTextForTransactionsBudgetsAndCategories() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        let tx = Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: checking)
        let budget = Budget(monthlyLimit: 100, month: FinanceStore.startOfMonth(.now), category: food)
        ctx.insert(checking); ctx.insert(food); ctx.insert(tx); ctx.insert(budget)
        try ctx.save()
        let store = makeFinanceStore(ctx)
        try store.load()

        #expect(store.deleteRequest(for: tx).title == "Delete “Coffee”?")
        #expect(store.deleteRequest(for: tx).message == "This can't be undone.")
        #expect(store.deleteRequest(for: budget).title == "Delete the Food budget?")
        #expect(store.deleteRequest(for: budget).message == "Your transactions stay as they are.")
        #expect(store.deleteRequest(for: food).title == "Delete “Food”?")
        #expect(store.deleteRequest(for: food).message
                == "Its budgets will be deleted, and its transactions will become uncategorized. This can't be undone.")
    }

    /// Regression (PR #239): a category delete takes its budgets, which every budget list must drop.

    @Test func aFailedDeleteSaysSoAndKeepsTheRow() throws {
        let ctx = ModelContext(try makeContainer())
        ctx.insert(Account(name: "Checking", type: .checking))
        try ctx.save()
        let accounts = SwitchableAccountRepository(SwiftDataAccountRepository(context: ctx))
        accounts.failDelete = true
        let store = makeFinanceStore(ctx, accounts: accounts)
        try store.load()

        store.deleteRequest(for: try #require(store.accounts.first)).perform()

        #expect(store.errorMessage == "Couldn't delete the account.")
        #expect(store.accounts.map(\.name) == ["Checking"])
    }
}
