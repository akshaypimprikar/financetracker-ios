import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

@Suite("ShowsErrors")
struct ShowsErrorsTests {
    private struct WorkFailed: Error {}

    @Test func attemptShowsTheMessageWhenTheWorkThrows() throws {
        let ctx = ModelContext(try makeContainer())
        let vm = BudgetViewModel(
            budgetRepo: FailingBudgetRepo(),
            transactionRepo: SwiftDataTransactionRepository(context: ctx),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        #expect(vm.errorMessage == nil)

        vm.attempt("Couldn't load your budgets.") { try vm.load() }

        #expect(vm.errorMessage == "Couldn't load your budgets.")
    }

    @Test func attemptLeavesNoMessageWhenTheWorkSucceeds() throws {
        let ctx = ModelContext(try makeContainer())
        let vm = AccountViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            transactionRepo: SwiftDataTransactionRepository(context: ctx)
        )
        var ran = false

        vm.attempt("Couldn't load your accounts.") { try vm.load(); ran = true }

        #expect(ran)
        #expect(vm.errorMessage == nil)
    }

    /// Every screen's view model reports failures the same way.
    @Test func everyScreenViewModelShowsErrors() throws {
        let ctx = ModelContext(try makeContainer())
        let accountRepo = SwiftDataAccountRepository(context: ctx)
        let transactionRepo = SwiftDataTransactionRepository(context: ctx)
        let categoryRepo = SwiftDataCategoryRepository(context: ctx)
        let budgetRepo = SwiftDataBudgetRepository(context: ctx)
        let screens: [any ShowsErrors] = [
            AccountViewModel(accountRepo: accountRepo, transactionRepo: transactionRepo),
            TransactionViewModel(transactionRepo: transactionRepo, accountRepo: accountRepo,
                                 categoryRepo: categoryRepo),
            DashboardViewModel(accountRepo: accountRepo, transactionRepo: transactionRepo,
                               budgetRepo: budgetRepo),
            BudgetViewModel(budgetRepo: budgetRepo, transactionRepo: transactionRepo,
                            categoryRepo: categoryRepo),
            CategoryViewModel(categoryRepo: categoryRepo),
        ]

        for screen in screens {
            screen.attempt("Failed.") { throw WorkFailed() }
            #expect(screen.errorMessage == "Failed.")
        }
    }
}
