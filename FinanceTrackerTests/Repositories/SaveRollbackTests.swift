import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

/// A save or delete that fails must leave nothing pending in the context: the next successful
/// save would otherwise store a failed Add (a duplicate once the user retries) or commit a delete
/// the user was told failed. A store reopened with `allowsSave: false` makes every save throw.
/// The context must also read back what the store holds, or the next reload shows the failed change.
@Suite("Repositories roll back a failed save")
struct SaveRollbackTests {

    private let schema = Schema([Account.self, Transaction.self, Category.self, Budget.self, ImportRecord.self])

    /// A context on a read-only copy of a store holding one of each model, plus a transfer from
    /// Checking to Savings. `danglingTransfer` deletes Savings the old way first, as builds before
    /// `delete` cleared the link did, so the transfer's link points at a deleted account.
    private func readOnlyContext(danglingTransfer: Bool = false) throws -> ModelContext {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rollback-\(UUID().uuidString).store")
        do {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)]))
            let account = Account(name: "Checking", type: .checking)
            let savings = Account(name: "Savings", type: .savings)
            let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
            ctx.insert(account); ctx.insert(savings); ctx.insert(food)
            ctx.insert(Transaction(date: .now, amount: 5, payee: "Coffee", type: .debit, account: account, category: food))
            ctx.insert(Transaction(date: .now, amount: 50, payee: "Move", type: .transfer, account: account, toAccount: savings))
            ctx.insert(Budget(monthlyLimit: 100, month: .now, category: food))
            ctx.insert(ImportRecord(filename: "bank.csv", importedAt: .now, transactionCount: 1))
            try ctx.save()
            if danglingTransfer { ctx.delete(savings); try ctx.save() }
        }
        let config = ModelConfiguration(schema: schema, url: url, allowsSave: false)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func payees(_ repo: SwiftDataTransactionRepository) throws -> [String] {
        try repo.fetchAll().map(\.payee).sorted()
    }

    @Test func accountSaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataAccountRepository(context: ctx)

        #expect(throws: (any Error).self) { try repo.save(Account(name: "New", type: .cash)) }
        #expect(!ctx.hasChanges)
        #expect(try repo.fetchAll().map(\.name) == ["Checking", "Savings"])
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll().first)) }
        #expect(!ctx.hasChanges)
        #expect(try repo.fetchAll().map(\.name) == ["Checking", "Savings"])
    }

    @Test func transactionSaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataTransactionRepository(context: ctx)
        let account = try #require(try SwiftDataAccountRepository(context: ctx).fetchAll().first)

        #expect(throws: (any Error).self) {
            try repo.save(Transaction(date: .now, amount: 1, payee: "New", type: .debit, account: account))
        }
        #expect(!ctx.hasChanges)
        #expect(try payees(repo) == ["Coffee", "Move"])
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll().first)) }
        #expect(!ctx.hasChanges)
        #expect(try payees(repo) == ["Coffee", "Move"])
    }

    @Test func categorySaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataCategoryRepository(context: ctx)

        #expect(throws: (any Error).self) {
            try repo.save(FinanceTracker.Category(name: "New", icon: "star", colorHex: "#00FF00", type: .expense))
        }
        #expect(!ctx.hasChanges)
        #expect(try repo.fetchAll().map(\.name) == ["Food"])
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll().first)) }
        #expect(!ctx.hasChanges)
        #expect(try repo.fetchAll().map(\.name) == ["Food"])
    }

    @Test func budgetSaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataBudgetRepository(context: ctx)
        let food = try #require(try SwiftDataCategoryRepository(context: ctx).fetchAll().first)

        #expect(throws: (any Error).self) { try repo.save(Budget(monthlyLimit: 5, month: .now, category: food)) }
        #expect(!ctx.hasChanges)
        #expect(try repo.fetchAll(for: .now).map(\.monthlyLimit) == [100])
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll(for: .now).first)) }
        #expect(!ctx.hasChanges)
        #expect(try repo.fetchAll(for: .now).map(\.monthlyLimit) == [100])
    }

    @Test func importRecordSaveAndDelete() throws {
        let ctx = try readOnlyContext()
        let repo = SwiftDataImportRecordRepository(context: ctx)

        #expect(throws: (any Error).self) {
            try repo.save(ImportRecord(filename: "new.csv", importedAt: .now, transactionCount: 2))
        }
        #expect(!ctx.hasChanges)
        #expect(try repo.fetchAll().map(\.filename) == ["bank.csv"])
        #expect(throws: (any Error).self) { try repo.delete(try #require(try repo.fetchAll().first)) }
        #expect(!ctx.hasChanges)
        #expect(try repo.fetchAll().map(\.filename) == ["bank.csv"])
    }

    @Test func aFailedAddThenAFailedDeleteLeaveBoth() throws {
        let ctx = try readOnlyContext()
        let accountRepo = SwiftDataAccountRepository(context: ctx)
        let transactionRepo = SwiftDataTransactionRepository(context: ctx)
        let coffee = try #require(try transactionRepo.fetchAll().first { $0.payee == "Coffee" })

        #expect(throws: (any Error).self) { try accountRepo.save(Account(name: "New", type: .cash)) }
        #expect(throws: (any Error).self) { try transactionRepo.delete(coffee) }
        #expect(try accountRepo.fetchAll().map(\.name) == ["Checking", "Savings"])
        #expect(try payees(transactionRepo) == ["Coffee", "Move"])
    }

    /// `delete` clears the transfer's link before deleting, so a failed delete must bring the link back too.
    @Test func aFailedDeleteOfATransferDestinationKeepsTheTransfer() throws {
        let ctx = try readOnlyContext()
        let accountRepo = SwiftDataAccountRepository(context: ctx)
        let savings = try #require(try accountRepo.fetchAll().first { $0.name == "Savings" })
        let savingsID = savings.persistentModelID

        #expect(throws: (any Error).self) { try accountRepo.delete(savings) }
        #expect(try accountRepo.fetchAll().map(\.name) == ["Checking", "Savings"])
        let move = try SwiftDataTransactionRepository(context: ctx).fetchAll().first { $0.payee == "Move" }
        #expect(move?.toAccount?.persistentModelID == savingsID)
    }

    @Test func aFailedCategoryDeleteKeepsItsBudgetsAndTransactions() throws {
        let ctx = try readOnlyContext()
        let food = try #require(try SwiftDataCategoryRepository(context: ctx).fetchAll().first)
        let foodID = food.persistentModelID

        #expect(throws: (any Error).self) { try SwiftDataCategoryRepository(context: ctx).delete(food) }
        #expect(try SwiftDataCategoryRepository(context: ctx).fetchAll().map(\.persistentModelID) == [foodID])
        #expect(try SwiftDataBudgetRepository(context: ctx).fetchAll(for: .now).map(\.category.persistentModelID) == [foodID])
        let coffee = try SwiftDataTransactionRepository(context: ctx).fetchAll().first { $0.payee == "Coffee" }
        #expect(coffee?.category?.persistentModelID == foodID)
    }

    /// Regression (code-review on PR #243): the launch repair's save failed, then an Add failed, and
    /// its rollback brought back the link to the deleted account, which traps when read.
    @Test func aFailedSaveKeepsALaunchRepairThatCouldNotSave() throws {
        let ctx = try readOnlyContext(danglingTransfer: true)
        let repo = SwiftDataAccountRepository(context: ctx)
        let existing = Set(try repo.fetchAll().map(\.persistentModelID))
        let transactionRepo = SwiftDataTransactionRepository(context: ctx)
        let dangling = try #require(try transactionRepo.fetchAll().first { $0.payee == "Move" }?.toAccount?.persistentModelID)
        try #require(!existing.contains(dangling))

        #expect(throws: (any Error).self) { try repo.clearLinksToDeletedAccounts() }
        #expect(throws: (any Error).self) { try repo.save(Account(name: "New", type: .cash)) }

        // Only `persistentModelID` is safe to read on a dangling link. Read twice: a reload reads more than once.
        for _ in 0..<2 {
            let move = try transactionRepo.fetchAll().first { $0.payee == "Move" }
            #expect(move?.toAccount?.persistentModelID == nil)
        }
    }
}
