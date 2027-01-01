import Foundation
import SwiftData

struct SwiftDataTransactionRepository: TransactionRepositoryProtocol {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() throws -> [Transaction] {
        let descriptor = FetchDescriptor<Transaction>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    func fetchRecent(limit: Int) throws -> [Transaction] {
        var descriptor = FetchDescriptor<Transaction>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return try context.fetch(descriptor)
    }

    func existsWithHash(_ hash: String) throws -> Bool {
        // Filter in memory — SwiftData optional-String predicate on importHash
        // requires in-memory filtering to avoid #Predicate limitations with optionals.
        var descriptor = FetchDescriptor<Transaction>()
        descriptor.fetchLimit = 1
        let all = try context.fetch(FetchDescriptor<Transaction>())
        return all.contains { $0.importHash == hash }
    }

    func save(_ transaction: Transaction) throws {
        context.insert(transaction)
        try context.saveOrRollback()
    }

    func delete(_ transaction: Transaction) throws {
        context.delete(transaction)
        try context.saveOrRollback()
    }
}
