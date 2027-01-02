import Foundation

protocol TransactionRepositoryProtocol {
    func fetchAll() throws -> [Transaction]
    func fetchRecent(limit: Int) throws -> [Transaction]
    func existsWithHash(_ hash: String) throws -> Bool
    func save(_ transaction: Transaction) throws
    func delete(_ transaction: Transaction) throws
}
