import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

/// A save or delete that fails must leave nothing pending in the context: the next successful
/// save would otherwise store a failed Add (a duplicate once the user retries) or commit a delete
/// the user was told failed. A store reopened with `allowsSave: false` makes every save throw.
@Suite("Repositories roll back a failed save")
struct SaveRollbackTests {

    private let schema = Schema([Account.self, Transaction.self, Category.self, Budget.self, ImportRecord.self])

    /// A context on a read-only copy of a store holding one of each model.
    private func readOnlyContext() throws -> ModelContext {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rollback-\(UUID().uuidString).store")
        do {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)]))
            let account = Account(name: "Checking", type: .checking)
            let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
            ctx.insert(account); ctx.insert(food)
            ctx.insert(Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: account, category: food))
            ctx.insert(Budget(monthlyLimit: 100, month: .now, category: food))
            try ctx.save()
        }
        let config = ModelConfiguration(schema: schema, url: url, allowsSave: false)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    @Test func accountSaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataAccountRepository(context: ctx)

        #expect(throws: (any Error).self) { try repo.save(Account(name: "New", type: .cash)) }
        #expect(!ctx.hasChanges)
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll().first)) }
        #expect(!ctx.hasChanges)
    }

    @Test func transactionSaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataTransactionRepository(context: ctx)
        let account = try #require(try SwiftDataAccountRepository(context: ctx).fetchAll().first)

        #expect(throws: (any Error).self) {
            try repo.save(Transaction(date: .now, amount: 1, payee: "New", type: .debit, account: account))
        }
        #expect(!ctx.hasChanges)
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll().first)) }
        #expect(!ctx.hasChanges)
    }

    @Test func categorySaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataCategoryRepository(context: ctx)

        #expect(throws: (any Error).self) {
            try repo.save(FinanceTracker.Category(name: "New", icon: "star", colorHex: "#00FF00", type: .expense))
        }
        #expect(!ctx.hasChanges)
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll().first)) }
        #expect(!ctx.hasChanges)
    }

    @Test func budgetSaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataBudgetRepository(context: ctx)
        let food = try #require(try SwiftDataCategoryRepository(context: ctx).fetchAll().first)

        #expect(throws: (any Error).self) { try repo.save(Budget(monthlyLimit: 5, month: .now, category: food)) }
        #expect(!ctx.hasChanges)
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll(for: .now).first)) }
        #expect(!ctx.hasChanges)
    }
}
