import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

@Suite("DeleteRequest")
struct DeleteRequestTests {

    @Test func accountRequestCountsOnlyTransactionsDeletedWithIt() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        let savings = Account(name: "Savings", type: .savings)
        ctx.insert(checking)
        ctx.insert(savings)
        ctx.insert(Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: checking))
        ctx.insert(Transaction(date: .now, amount: 9, payee: "Lunch", type: .debit, account: checking))
        // A transfer into Checking belongs to Savings and stays when Checking is deleted.
        ctx.insert(Transaction(date: .now, amount: 100, payee: "Move", type: .transfer,
                               account: savings, toAccount: checking))
        try ctx.save()
        let vm = AccountViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            transactionRepo: SwiftDataTransactionRepository(context: ctx)
        )
        try vm.load()

        let request = vm.deleteRequest(for: checking)

        #expect(request.title == "Delete “Checking”?")
        #expect(request.message == "Its 2 transactions will be deleted too. This can't be undone.")
        request.perform()
        #expect(vm.accounts.map(\.name) == ["Savings"])
        #expect(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.payee) == ["Move"])
        #expect(vm.errorMessage == nil)
    }

    @Test func accountRequestNamesOneTransactionInTheSingular() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        ctx.insert(checking)
        ctx.insert(Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: checking))
        try ctx.save()
        let vm = AccountViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            transactionRepo: SwiftDataTransactionRepository(context: ctx)
        )

        #expect(vm.deleteRequest(for: checking).message
                == "Its 1 transaction will be deleted too. This can't be undone.")
    }

    @Test func accountRequestWithoutTransactions() throws {
        let ctx = ModelContext(try makeContainer())
        let empty = Account(name: "Empty", type: .cash)
        ctx.insert(empty)
        try ctx.save()
        let vm = AccountViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            transactionRepo: SwiftDataTransactionRepository(context: ctx)
        )

        #expect(vm.deleteRequest(for: empty).message == "This can't be undone.")
    }

    @Test func transactionRequestNamesThePayeeAndDeletes() throws {
        let ctx = ModelContext(try makeContainer())
        let checking = Account(name: "Checking", type: .checking)
        ctx.insert(checking)
        let coffee = Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: checking)
        ctx.insert(coffee)
        try ctx.save()
        let vm = TransactionViewModel(
            transactionRepo: SwiftDataTransactionRepository(context: ctx),
            accountRepo: SwiftDataAccountRepository(context: ctx),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()

        let request = vm.deleteRequest(for: coffee)

        #expect(request.title == "Delete “Coffee”?")
        #expect(request.message == "This can't be undone.")
        request.perform()
        #expect(vm.transactions.isEmpty)
    }

    @Test func budgetRequestNamesTheCategoryAndDeletes() throws {
        let ctx = ModelContext(try makeContainer())
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(food)
        try ctx.save()
        let vm = BudgetViewModel(
            budgetRepo: SwiftDataBudgetRepository(context: ctx),
            transactionRepo: SwiftDataTransactionRepository(context: ctx),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.add(category: food, monthlyLimit: 300)
        let budget = try #require(vm.budgets.first?.0)

        let request = vm.deleteRequest(for: budget)

        #expect(request.title == "Delete the Food budget?")
        #expect(request.message == "Your transactions stay as they are.")
        request.perform()
        #expect(vm.budgets.isEmpty)
    }

    @Test func categoryRequestSaysWhatHappensToBudgetsAndTransactions() throws {
        let ctx = ModelContext(try makeContainer())
        let vm = CategoryViewModel(categoryRepo: SwiftDataCategoryRepository(context: ctx))
        try vm.add(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        let food = try #require(vm.categories.first)

        let request = vm.deleteRequest(for: food)

        #expect(request.title == "Delete “Food”?")
        #expect(request.message
                == "Its budgets will be deleted, and its transactions will become uncategorized. This can't be undone.")
        request.perform()
        #expect(vm.categories.isEmpty)
    }

    @Test func aFailedDeleteShowsAnError() throws {
        let ctx = ModelContext(try makeContainer())
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(food)
        let budget = Budget(monthlyLimit: 300, month: .now, category: food)
        let vm = BudgetViewModel(
            budgetRepo: DeleteFailsBudgetRepo(),
            transactionRepo: SwiftDataTransactionRepository(context: ctx),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        vm.deleteRequest(for: budget).perform()

        #expect(vm.errorMessage == "Couldn't delete the budget.")
    }
}

/// The delete itself throws, so nothing was saved.
private struct DeleteFailsBudgetRepo: BudgetRepositoryProtocol {
    struct DeleteFailed: Error {}
    func fetchAll(for month: Date) throws -> [Budget] { [] }
    func fetch(for category: FinanceTracker.Category, in month: Date) throws -> Budget? { nil }
    func save(_ budget: Budget) throws {}
    func delete(_ budget: Budget) throws { throw DeleteFailed() }
}
