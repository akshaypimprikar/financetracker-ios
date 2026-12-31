import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

@Suite("Transaction.isRemovedFromStore")
struct TransactionRemovedFromStoreTests {

    @Test func savedTransactionIsNotRemoved() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        let tx = Transaction(date: .now, amount: 25, payee: "Coffee", type: .debit, account: account)
        ctx.insert(tx)
        try ctx.save()

        #expect(!tx.isRemovedFromStore)
    }

    /// Deleting an account deletes its transactions. Any persisted property read on one of
    /// those then traps, so this check must not read any.
    @Test func transactionOfADeletedAccountIsRemoved() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        let tx = Transaction(date: .now, amount: 25, payee: "Coffee", type: .debit, account: account)
        ctx.insert(tx)
        try ctx.save()

        try SwiftDataAccountRepository(context: ctx).delete(account)

        #expect(tx.isRemovedFromStore)
    }

    @Test func deletedTransactionIsRemoved() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        let tx = Transaction(date: .now, amount: 25, payee: "Coffee", type: .debit, account: account)
        ctx.insert(tx)
        try ctx.save()

        try SwiftDataTransactionRepository(context: ctx).delete(tx)

        #expect(tx.isRemovedFromStore)
    }
}
