import SwiftData

extension ModelContext {
    /// Saves, or on failure discards every unsaved change and rethrows. Without the rollback a
    /// failed insert or delete stays pending and rides along with the next successful save.
    func saveOrRollback() throws {
        do {
            try save()
        } catch {
            rollback()
            settleAfterRollback()
            throw error
        }
    }

    /// After a failed save, the first fetch of each model type following `rollback()` still returns
    /// the rolled-back inserts and deletes; the fetches after it match the store (iOS 26.4, see
    /// `SaveRollbackTests`). Reading a rolled-back transaction from that first fetch traps, so each
    /// type the app writes is fetched once here and the caller's next reload reads what the store
    /// holds. `ImportRecord` is not: nothing inserts or deletes one now.
    ///
    /// The rollback also undoes a launch repair whose own save failed, which brings back links to
    /// deleted accounts. They are cleared again and saved with the next successful save.
    private func settleAfterRollback() {
        _ = try? fetch(FetchDescriptor<Account>())
        _ = try? fetch(FetchDescriptor<Transaction>())
        _ = try? fetch(FetchDescriptor<Category>())
        _ = try? fetch(FetchDescriptor<Budget>())
        // Best effort: the caller is already reporting the failed save.
        try? clearDanglingTransferLinks()
    }

    /// Sets `toAccount` to nil where it names an account that no longer exists. Doesn't save.
    /// Any property read on a deleted `toAccount` traps, `id` included; only `persistentModelID` is safe.
    func clearDanglingTransferLinks() throws {
        let existing = Set(try fetch(FetchDescriptor<Account>()).map(\.persistentModelID))
        for transaction in try fetch(FetchDescriptor<Transaction>()) {
            if let link = transaction.toAccount, !existing.contains(link.persistentModelID) {
                transaction.toAccount = nil
            }
        }
    }
}
