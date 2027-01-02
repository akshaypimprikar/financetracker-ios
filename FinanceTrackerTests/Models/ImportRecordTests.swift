import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

/// The app no longer writes `ImportRecord`, but stores from earlier builds hold some, so the model
/// stays in SchemaV1. A store holding one must still open through the app's migration plan.
@Suite("ImportRecord")
struct ImportRecordTests {
    @Test func aStoreWithAnOldImportRecordStillOpens() throws {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("import-record-\(UUID().uuidString).store")
        do {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)]))
            ctx.insert(ImportRecord(filename: "import.csv", transactionCount: 3))
            try ctx.save()
        }

        let reopened = try ModelContainer(for: schema, migrationPlan: FinanceTrackerMigrationPlan.self,
                                          configurations: [ModelConfiguration(schema: schema, url: url)])
        let records = try ModelContext(reopened).fetch(FetchDescriptor<ImportRecord>())
        #expect(records.map(\.transactionCount) == [3])
        #expect(records.map(\.source) == ["CSV"])
    }
}
