import Foundation
import SwiftData

struct SwiftDataAccountRepository: AccountRepositoryProtocol {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() throws -> [Account] {
        let descriptor = FetchDescriptor<Account>(
            sortBy: [SortDescriptor(\.name)]
        )
        return try context.fetch(descriptor)
    }

    func fetchAllActive() throws -> [Account] {
        let descriptor = FetchDescriptor<Account>(
            predicate: #Predicate { !$0.isArchived },
            sortBy: [SortDescriptor(\.name)]
        )
        return try context.fetch(descriptor)
    }

    func fetch(id: UUID) throws -> Account? {
        let descriptor = FetchDescriptor<Account>(
            predicate: #Predicate { $0.id == id }
        )
        return try context.fetch(descriptor).first
    }

    func save(_ account: Account) throws {
        context.insert(account)
        try context.save()
    }

    /// `Transaction.toAccount` has no inverse, so SwiftData doesn't clear it when the account goes
    /// away, and reading the dangling link traps. Cleared here instead of with a new inverse
    /// relationship, which would change `SchemaV1` for existing stores.
    func delete(_ account: Account) throws {
        let accountID = account.id
        // Filter in memory, as in SwiftDataTransactionRepository: #Predicate is limited with optional chaining.
        for transaction in try context.fetch(FetchDescriptor<Transaction>())
        where transaction.toAccount?.id == accountID {
            transaction.toAccount = nil
        }
        context.delete(account)
        try context.save()
    }

    /// Repairs stores written before `delete` cleared the link. Any property read on a deleted
    /// `toAccount` traps, `id` included; only `persistentModelID` is safe.
    func clearLinksToDeletedAccounts() throws {
        let existing = Set(try context.fetch(FetchDescriptor<Account>()).map(\.persistentModelID))
        for transaction in try context.fetch(FetchDescriptor<Transaction>()) {
            if let link = transaction.toAccount, !existing.contains(link.persistentModelID) {
                transaction.toAccount = nil
            }
        }
        if context.hasChanges { try context.save() }
    }
}
