import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

@Suite("SwiftDataAccountRepository")
struct SwiftDataAccountRepositoryTests {

    @Test func fetchAllReturnsSortedByName() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataAccountRepository(context: ctx)

        try repo.save(Account(name: "Savings", type: .savings))
        try repo.save(Account(name: "Checking", type: .checking))

        let results = try repo.fetchAll()
        #expect(results.count == 2)
        #expect(results[0].name == "Checking")
        #expect(results[1].name == "Savings")
    }

    @Test func fetchByIdReturnsMatchingAccount() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataAccountRepository(context: ctx)

        let account = Account(name: "Checking", type: .checking)
        try repo.save(account)

        let found = try repo.fetch(id: account.id)
        #expect(found?.id == account.id)
        #expect(found?.name == "Checking")
    }

    @Test func fetchByIdReturnsNilForUnknownId() throws {
        let container = try makeContainer()
        let repo = SwiftDataAccountRepository(context: ModelContext(container))

        let result = try repo.fetch(id: UUID())
        #expect(result == nil)
    }

    @Test func fetchAllActiveExcludesArchivedAccounts() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataAccountRepository(context: ctx)

        try repo.save(Account(name: "Active Checking", type: .checking, isArchived: false))
        try repo.save(Account(name: "Archived Savings", type: .savings, isArchived: true))

        let active = try repo.fetchAllActive()
        #expect(active.count == 1)
        #expect(active[0].name == "Active Checking")
    }

    @Test func deleteRemovesAccount() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let repo = SwiftDataAccountRepository(context: ctx)

        let account = Account(name: "Checking", type: .checking)
        try repo.save(account)
        #expect(try repo.fetchAll().count == 1)

        try repo.delete(account)
        #expect(try repo.fetchAll().isEmpty)
    }

    /// Saves a 400 transfer from "Checking" (opening balance 1000) to "Savings".
    private func insertTransfer(into ctx: ModelContext) throws -> (source: Account, destination: Account) {
        let source = Account(name: "Checking", type: .checking, openingBalance: 1000)
        let destination = Account(name: "Savings", type: .savings)
        ctx.insert(source)
        ctx.insert(destination)
        ctx.insert(Transaction(date: .now, amount: 400, payee: "Move", type: .transfer,
                               account: source, toAccount: destination))
        try ctx.save()
        return (source, destination)
    }

    /// Reading a deleted `toAccount` trapped inside SwiftData (in the `Account.name` getter), so
    /// the transfer has to come back with the link cleared, from a context that never saw the delete.
    @Test func deletingTransferDestinationClearsTheLink() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let (_, destination) = try insertTransfer(into: ctx)

        try SwiftDataAccountRepository(context: ctx).delete(destination)

        let fresh = ModelContext(container)
        let remaining = try SwiftDataTransactionRepository(context: fresh).fetchAll()
        #expect(remaining.count == 1)
        let transfer = try #require(remaining.first)
        try #require(transfer.toAccount == nil)
        #expect(BalanceService().balance(for: transfer.account, transactions: remaining) == 600)
    }

    @Test func deletingTransferSourceDeletesTheTransferAndKeepsTheDestination() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let (source, _) = try insertTransfer(into: ctx)

        try SwiftDataAccountRepository(context: ctx).delete(source)

        let fresh = ModelContext(container)
        #expect(try SwiftDataTransactionRepository(context: fresh).fetchAll().isEmpty)
        #expect(try SwiftDataAccountRepository(context: fresh).fetchAll().map(\.name) == ["Savings"])
    }

    /// Builds before `delete` cleared the link left it dangling in the store, so this deletes the
    /// destination the old way, then reopens the file as the next launch would.
    @Test func linksLeftByEarlierDeletesAreClearedAndTheRestKept() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDataAccountRepositoryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let schema = Schema(versionedSchema: SchemaV1.self)
        let config = ModelConfiguration(schema: schema, url: dir.appendingPathComponent("store.sqlite"))

        do {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
            let (source, destination) = try insertTransfer(into: ctx)
            let other = Account(name: "Other", type: .savings)
            ctx.insert(other)
            ctx.insert(Transaction(date: .now, amount: 100, payee: "Kept", type: .transfer,
                                   account: source, toAccount: other))
            try ctx.save()
            ctx.delete(destination)
            try ctx.save()
        }

        let container = try ModelContainer(for: schema, configurations: [config])
        try SwiftDataAccountRepository(context: ModelContext(container)).clearLinksToDeletedAccounts()

        // A second context sees the repair only if it was saved.
        let ctx = ModelContext(container)
        let accountRepo = SwiftDataAccountRepository(context: ctx)
        let transactionRepo = SwiftDataTransactionRepository(context: ctx)
        let transfers = try transactionRepo.fetchAll()
        #expect(transfers.count == 2)
        try #require(transfers.first { $0.payee == "Move" }?.toAccount == nil)
        #expect(transfers.first { $0.payee == "Kept" }?.toAccount?.name == "Other")

        let dashboard = DashboardViewModel(accountRepo: accountRepo, transactionRepo: transactionRepo,
                                           budgetRepo: SwiftDataBudgetRepository(context: ctx))
        try dashboard.load()
        #expect(dashboard.netWorth == 600)
    }
}
