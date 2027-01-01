import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

/// TEMPORARY: checks FinanceStore shows the same numbers as the view models it replaces, on the
/// demo data. Deleted with those view models.
@MainActor
@Suite("FinanceStore parity with the old view models")
struct FinanceStoreParityTests {

    @Test(arguments: [0, -2]) func sameNumbersAsTheOldViewModels(budgetMonthOffset: Int) throws {
        let ctx = ModelContext(try makeContainer())
        DemoDataSeeder.seed(into: ctx)
        try ctx.save()
        let accountRepo = SwiftDataAccountRepository(context: ctx)
        let transactionRepo = SwiftDataTransactionRepository(context: ctx)
        let categoryRepo = SwiftDataCategoryRepository(context: ctx)
        let budgetRepo = SwiftDataBudgetRepository(context: ctx)
        let month = Calendar.current.date(byAdding: .month, value: budgetMonthOffset,
                                          to: FinanceStore.startOfMonth(.now))!

        let store = FinanceStore(accountRepo: accountRepo, transactionRepo: transactionRepo,
                                 categoryRepo: categoryRepo, budgetRepo: budgetRepo)
        store.budgetMonth = month
        try store.load()
        let accountVM = AccountViewModel(accountRepo: accountRepo, transactionRepo: transactionRepo)
        try accountVM.load()
        let dashboardVM = DashboardViewModel(accountRepo: accountRepo, transactionRepo: transactionRepo, budgetRepo: budgetRepo)
        try dashboardVM.load()
        let budgetVM = BudgetViewModel(budgetRepo: budgetRepo, transactionRepo: transactionRepo, categoryRepo: categoryRepo)
        budgetVM.selectedMonth = month
        try budgetVM.load()
        let transactionVM = TransactionViewModel(transactionRepo: transactionRepo, accountRepo: accountRepo, categoryRepo: categoryRepo)
        try transactionVM.load()

        #expect(store.accounts.map(\.id) == accountVM.accounts.map(\.id))
        for account in store.accounts {
            #expect(store.balance(for: account) == accountVM.balance(for: account))
            #expect(store.transactions(for: account).map(\.id) == accountVM.transactions(for: account).map(\.id))
            #expect(store.runningBalance(for: account).map(\.balance) == accountVM.runningBalanceData(for: account).map(\.balance))
            #expect(store.deleteRequest(for: account).message == accountVM.deleteRequest(for: account).message)
        }
        #expect(store.netWorth == accountVM.netWorth())
        #expect(store.netWorth == dashboardVM.netWorth)
        #expect(store.currency == dashboardVM.currency)
        #expect(store.spendingThisMonth == dashboardVM.spendingThisMonth)
        #expect(Dictionary(uniqueKeysWithValues: store.categorySpending.map { ($0.category.id, $0.amount) })
                == Dictionary(uniqueKeysWithValues: dashboardVM.categorySpending.map { ($0.category.id, $0.amount) }))
        #expect(store.recentTransactions.map(\.id) == dashboardVM.recentTransactions.map(\.id))
        #expect(store.thisMonthBudgets.map { [$0.0.id.uuidString, "\($0.1.spent)", "\($0.1.limit)"] }
                == dashboardVM.budgetProgresses.map { [$0.0.id.uuidString, "\($0.1.spent)", "\($0.1.limit)"] })
        #expect(store.budgets.map { [$0.0.id.uuidString, "\($0.1.spent)", "\($0.1.limit)"] }
                == budgetVM.budgets.map { [$0.0.id.uuidString, "\($0.1.spent)", "\($0.1.limit)"] })
        #expect(store.unbudgetedCategories.map(\.id) == budgetVM.unbudgetedCategories.map(\.id))
        #expect(!store.budgets.isEmpty || budgetMonthOffset != 0)
        for (budget, _) in store.budgets {
            #expect(store.spendingHistory(for: budget.category).map(\.spent)
                    == budgetVM.monthlySpendingHistory(for: budget.category).map(\.spent))
            #expect(store.spendingHistory(for: budget.category).map(\.month)
                    == budgetVM.monthlySpendingHistory(for: budget.category).map(\.month))
        }
        #expect(store.filteredTransactions.map(\.id) == transactionVM.filteredTransactions.map(\.id))
        let someAccount = try #require(store.accounts.first)
        store.filterAccount = someAccount
        store.searchText = "a"
        transactionVM.selectedAccount = someAccount
        transactionVM.searchText = "a"
        #expect(store.filteredTransactions.map(\.id) == transactionVM.filteredTransactions.map(\.id))
    }
}
