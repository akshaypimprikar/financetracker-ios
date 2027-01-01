import SwiftData

extension ModelContext {
    /// Saves, or on failure discards every unsaved change and rethrows. Without the rollback a
    /// failed insert or delete stays pending and rides along with the next successful save.
    func saveOrRollback() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
