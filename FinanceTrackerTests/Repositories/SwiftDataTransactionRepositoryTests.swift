import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

@Suite("SwiftDataTransactionRepository")
struct SwiftDataTransactionRepositoryTests {

    @Test func existsWithHashReturnsTrueForDuplicate() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataTransactionRepository(context: ctx)

        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)

        let hash = "abc123"
        let tx = Transaction(date: .now, amount: 10, payee: "Coffee", type: .debit, importHash: hash, account: account)
        try repo.save(tx)

        #expect(try repo.existsWithHash(hash) == true)
        #expect(try repo.existsWithHash("different") == false)
    }

    @Test func fetchAllReturnsAllTransactions() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataTransactionRepository(context: ctx)

        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try repo.save(Transaction(date: .now, amount: 10, payee: "Coffee", type: .debit, account: account))
        try repo.save(Transaction(date: .now, amount: 50, payee: "Salary", type: .credit, account: account))

        let results = try repo.fetchAll()
        #expect(results.count == 2)
    }

    @Test func fetchRecentReturnsLimitedResults() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataTransactionRepository(context: ctx)

        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        for i in 1...5 {
            try repo.save(Transaction(date: .now, amount: Decimal(i * 10), payee: "Tx\(i)",
                                      type: .debit, account: account))
        }

        let recent = try repo.fetchRecent(limit: 3)
        #expect(recent.count == 3)
    }

    @Test func existsWithHashReturnsFalseForNilImportHash() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataTransactionRepository(context: ctx)

        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        // Transaction with no importHash
        try repo.save(Transaction(date: .now, amount: 10, payee: "NoHash", type: .debit, account: account))

        #expect(try repo.existsWithHash("somehash") == false)
    }

    @Test func deleteRemovesTransaction() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataTransactionRepository(context: ctx)

        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        let tx = Transaction(date: .now, amount: 10, payee: "Coffee", type: .debit, account: account)
        try repo.save(tx)
        #expect(try repo.fetchAll().count == 1)

        try repo.delete(tx)
        #expect(try repo.fetchAll().isEmpty)
    }
}
