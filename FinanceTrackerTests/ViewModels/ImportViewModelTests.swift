import Testing
import Foundation
import SwiftData
@testable import FinanceTracker

// @MainActor: ImportViewModel is main-actor isolated (the app target's default isolation);
// the test target has none, so without this the tests touch it from background threads,
// racing the import task's main-actor `defer` (a ThreadSanitizer abort, issue #136).
// timeLimit: a regression that never reaches a fake's wait point (save() or the suggester)
// leaves `waitUntilChunksStarted`/`waitUntilCalled` suspended; the limit cancels the test,
// the cancelled wait throws, and the test fails instead of hanging. It covers only those
// waits: `waitForImport()` and `loadTask.value` await unstructured tasks that ignore
// cancellation, so a hang inside the import or suggestion task still hangs the run.
@Suite("ImportViewModel", .timeLimit(.minutes(1)))
@MainActor
struct ImportViewModelTests {

    @Test func loadCSVAdvancesToColumnMapping() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        let csv = "date,amount,payee\n2026-05-01,25.50,Coffee Shop"
        vm.loadCSV(csv)

        #expect(vm.step == .columnMapping)
        #expect(!vm.csvSampleRows.isEmpty)
    }

    @Test func loadCSVPreviewSplitsQuoteAware() throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        vm.loadCSV("date,amount,payee\n2026-05-01,12.50,\"Smith; Co\"")

        #expect(vm.csvSampleRows == [["date", "amount", "payee"], ["2026-05-01", "12.50", "Smith; Co"]])
    }

    @Test func applyMappingParsesTransactions() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        let csv = "date,amount,payee\n2026-05-01,25.50,Coffee Shop\n2026-05-02,1200.00,Rent"
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        #expect(vm.step == .preview)
        #expect(vm.pendingTransactions.count == 2)
        #expect(vm.skippedCount == 0)
    }

    @Test func applyMappingDeduplicatesAgainstExistingHashes() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)

        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 1))!
        let hash = CSVImportService.importHash(
            date: date, amount: Decimal(string: "25.50")!, payee: "Coffee Shop"
        )

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(existingHashes: [hash]),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        let csv = "date,amount,payee\n2026-05-01,25.50,Coffee Shop\n2026-05-02,50.00,Grocery"
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        #expect(vm.pendingTransactions.count == 1)
        #expect(vm.skippedCount == 1)
        #expect(vm.pendingTransactions[0].payee == "Grocery")
    }

    @Test func applyMappingFromAResetSessionDoesNotWrite() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let fake = FakeTransactionImportWriting()
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        vm.loadCSV("date,amount,payee\n2026-05-01,25.50,Coffee Shop")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)

        fake.holdExistingHashes()
        let parse = Task { try await vm.applyMapping(mapping) }
        try await fake.waitUntilExistingHashesStarted(1)   // applyMapping is now mid-flight
        vm.reset()
        fake.releaseExistingHashes()
        // Throws, so ImportSheet's Task skips its success path (loadSuggestions) for the stale parse.
        await #expect(throws: CancellationError.self) { try await parse.value }

        #expect(vm.step == .filePicker)
        #expect(vm.pendingTransactions.isEmpty)
    }

    @Test func supersededApplyMappingThrowsCancellationAndTheNewerOneWins() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let fake = FakeTransactionImportWriting()
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        vm.loadCSV("date,amount,payee\n2026-05-01,25.50,Coffee Shop")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)

        // A double tap of Parse & Preview: the second tap lands while the first is mid-flight.
        fake.holdExistingHashes()
        let first = Task { try await vm.applyMapping(mapping) }
        try await fake.waitUntilExistingHashesStarted(1)
        let second = Task { try await vm.applyMapping(mapping) }
        try await fake.waitUntilExistingHashesStarted(2)
        fake.releaseExistingHashes()

        await #expect(throws: CancellationError.self) { try await first.value }
        try await second.value
        #expect(vm.step == .preview)
        #expect(vm.pendingTransactions.map(\.payee) == ["Coffee Shop"])
    }

    @Test func supersededApplyMappingFailureThrowsCancellationNotTheError() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let fake = FakeTransactionImportWriting()
        fake.setFailNextExistingHashes(TransactionImportError.accountNotFound)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        vm.loadCSV("date,amount,payee\n2026-05-01,25.50,Coffee Shop")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)

        fake.holdExistingHashes()
        let parse = Task { try await vm.applyMapping(mapping) }
        try await fake.waitUntilExistingHashesStarted(1)
        vm.reset()
        fake.releaseExistingHashes()

        // The failure belongs to a session the user left, so it must not raise the mapping-failed alert.
        await #expect(throws: CancellationError.self) { try await parse.value }
        #expect(vm.importFailure == nil)
    }

    @Test func applyMappingStillThrowsOnExistingHashesFailure() async throws {
        // Mirrors ImportSheet's own do/catch around `applyMapping()`: the ViewModel
        // keeps throwing (unchanged contract for existing callers), and the caller is
        // responsible for calling `markMappingFailed()` to surface it — see next test.
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let fake = FakeTransactionImportWriting()
        fake.setFailNextExistingHashes(TransactionImportError.accountNotFound)

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        let csv = "date,amount,payee\n2026-05-01,25.50,Coffee Shop"
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)

        await #expect(throws: TransactionImportError.self) {
            try await vm.applyMapping(mapping)
        }
        #expect(vm.step == .columnMapping)
    }

    @Test func markMappingFailedSetsMappingFailedImportFailure() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        #expect(vm.importFailure == nil)
        vm.markMappingFailed()
        #expect(vm.importFailure == .mappingFailed)
    }

    @Test func markLoadFailedSetsLoadFailedImportFailure() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        #expect(vm.importFailure == nil)
        vm.markLoadFailed()
        #expect(vm.importFailure == .loadFailed)
    }

    @Test func markFileUnreadableSetsFileUnreadableImportFailure() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )

        #expect(vm.importFailure == nil)
        vm.markFileUnreadable()
        #expect(vm.importFailure == .fileUnreadable)
    }

    @Test func startImportChunksAndReportsCompletionProgress() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let fake = FakeTransactionImportWriting()
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            chunkSize: 2
        )
        try vm.load()
        vm.selectedAccount = account

        let csv = "date,amount,payee\n" + (1...5).map { "2026-05-0\($0),10.00,Payee\($0)" }.joined(separator: "\n")
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.startImport(filename: "test.csv")
        await vm.waitForImport()
        #expect(!vm.isImporting)

        // progress is 0 here, not 1.0 — reset() (called on successful completion, see
        // below) zeroes it as part of returning the ViewModel to its ready state, and
        // that happens before the import task's `defer { importTask = nil }`, which
        // waitForImport() waits out. Chunk/record assertions below are the meaningful
        // completion checks.
        let savedChunkCount = fake.savedChunkCount
        #expect(savedChunkCount == 3)   // 5 items, chunkSize 2 → chunks of 2, 2, 1
        #expect(vm.step == .filePicker)
        #expect(vm.progress == 0)
        #expect(vm.importFailure == nil)

        let records = try SwiftDataImportRecordRepository(context: ctx).fetchAll()
        #expect(records.count == 1)
        #expect(records[0].transactionCount == 5)
    }

    @Test func startImportIgnoresSecondCallWhileFirstIsInFlight() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let fake = FakeTransactionImportWriting()
        fake.setDelayPerChunk(.milliseconds(200))
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            chunkSize: 1
        )
        try vm.load()
        vm.selectedAccount = account

        let csv = "date,amount,payee\n" + (1...3).map { "2026-05-0\($0),10.00,Payee\($0)" }.joined(separator: "\n")
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.startImport(filename: "first.csv")
        vm.startImport(filename: "second.csv")   // re-entrant call while isImporting — must be a no-op
        await vm.waitForImport()
        #expect(!vm.isImporting)

        let records = try SwiftDataImportRecordRepository(context: ctx).fetchAll()
        #expect(records.count == 1)
        #expect(records[0].filename == "first.csv")
    }

    @Test func cancelImportClearsPendingTransactionsToPreventStaleRetry() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let fake = FakeTransactionImportWriting()
        fake.setDelayPerChunk(.milliseconds(200))
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            chunkSize: 1
        )
        try vm.load()
        vm.selectedAccount = account

        let csv = "date,amount,payee\n" + (1...5).map { "2026-05-0\($0),10.00,Payee\($0)" }.joined(separator: "\n")
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.startImport(filename: "test.csv")
        try await fake.waitUntilChunksStarted(1)   // deterministic: at least one chunk write is in flight
        vm.cancelImport()
        await vm.waitForImport()
        #expect(!vm.isImporting)

        let savedChunkCount = fake.savedChunkCount
        #expect(savedChunkCount < 5)   // cancellation interrupted at least one in-flight chunk

        // Regression guard: a stale pendingTransactions list after cancellation would let
        // a re-tap of Import re-send rows already persisted by the completed chunks above —
        // duplicate transactions in a finance app. Must be cleared, forcing a fresh
        // applyMapping() dedup pass before another import attempt.
        #expect(vm.pendingTransactions.isEmpty)
        // A user-initiated cancel is not an error to alert about — importFailure
        // stays nil, unlike a genuine chunk failure (see the tests below).
        #expect(vm.importFailure == nil)
    }

    @Test func staleTaskCompletionDoesNotClobberNewerSession() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let fake = FakeTransactionImportWriting()
        fake.setDelayPerChunk(.milliseconds(300))
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            chunkSize: 1
        )
        try vm.load()
        vm.selectedAccount = account
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)

        // Session A: start a slow import, then cancel it exactly like the toolbar
        // Cancel button does (cancelImport() + reset()).
        vm.loadCSV("date,amount,payee\n2026-05-01,10.00,SessionA")
        try await vm.applyMapping(mapping)
        vm.startImport(filename: "sessionA.csv")
        vm.cancelImport()
        vm.reset()

        // Session B: start a fresh, unrelated session immediately, while session
        // A's cancelled task is still asleep (300ms delay) and hasn't reached its
        // catch block yet.
        vm.loadCSV("date,amount,payee\n2026-05-02,20.00,SessionB")
        try await vm.applyMapping(mapping)

        #expect(vm.step == .preview)
        #expect(vm.pendingTransactions.map(\.payee) == ["SessionB"])

        // Let session A's stale task actually unwind and attempt its now-stale
        // mutations: wait on the task itself, not a guessed 400ms sleep.
        await vm.waitForImport()

        // Regression guard: without the generation guard, session A's delayed
        // catch block would wipe out session B's state set up above.
        #expect(vm.step == .preview)
        #expect(vm.pendingTransactions.map(\.payee) == ["SessionB"])
        #expect(vm.importFailure == nil)
    }

    @Test func startImportDoesNotWriteImportRecordWhenNoChunkSucceeds() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let fake = FakeTransactionImportWriting()
        fake.setFailNextSave(with: TransactionImportError.accountNotFound)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.selectedAccount = account

        let csv = "date,amount,payee\n2026-05-01,25.50,Coffee Shop"
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.startImport(filename: "test.csv")
        await vm.waitForImport()
        #expect(!vm.isImporting)

        // No chunk succeeded (single chunk, single row, fails immediately) — no
        // best-effort ImportRecord is written since there's nothing to record.
        // pendingTransactions is cleared (stale-retry protection), and the failure
        // is captured on importFailure with an accurate zero persisted count.
        let records = try SwiftDataImportRecordRepository(context: ctx).fetchAll()
        #expect(records.isEmpty)
        #expect(vm.pendingTransactions.isEmpty)
        #expect(vm.importFailure == .partiallyFailed(persistedCount: 0))
    }

    @Test func startImportWritesPartialAuditRecordWhenSomeChunksSucceedBeforeFailure() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let fake = FakeTransactionImportWriting()
        // Exactly one chunk succeeds regardless of TaskGroup scheduling order — see
        // setFailAfter's doc comment. Deterministic without depending on which
        // specific chunk wins the race to run first.
        fake.setFailAfter(successfulSaves: 1)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            chunkSize: 1
        )
        try vm.load()
        vm.selectedAccount = account

        let csv = "date,amount,payee\n" + (1...3).map { "2026-05-0\($0),10.00,Payee\($0)" }.joined(separator: "\n")
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.startImport(filename: "test.csv")
        await vm.waitForImport()
        #expect(!vm.isImporting)

        // Regression guard for the "silent partial persist, zero audit trail" bug:
        // one chunk's worth of transactions is durably in the store with no record
        // of it, unless a best-effort ImportRecord is written for what landed.
        let records = try SwiftDataImportRecordRepository(context: ctx).fetchAll()
        #expect(records.count == 1)
        #expect(records[0].transactionCount == 1)
        #expect(vm.pendingTransactions.isEmpty)
        #expect(vm.importFailure == .partiallyFailed(persistedCount: 1))
    }

    @Test func startImportReportsRecordSaveFailureSeparatelyFromChunkFailure() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        // Real actor (not the fake) so transactions genuinely land in the store —
        // this test's whole point is proving the data survives even though the
        // bookkeeping write fails.
        let importActor = TransactionImportActor(modelContainer: container)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: FailingImportRecordRepo(),
            importWriter: importActor,
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.selectedAccount = account

        let csv = "date,amount,payee\n2026-05-01,25.50,Coffee Shop\n2026-05-02,1200.00,Rent"
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.startImport(filename: "test.csv")
        await vm.waitForImport()
        #expect(!vm.isImporting)

        // Regression guard for the "successful import misreported as total failure"
        // bug: both transactions are genuinely persisted (verified via a fresh fetch,
        // independent of the ViewModel's own state) even though the ImportRecord
        // save failed, and the failure is distinguishable from a chunk failure.
        let persisted = try SwiftDataTransactionRepository(context: ctx).fetchAll()
        #expect(persisted.count == 2)
        #expect(vm.importFailure == .recordSaveFailed(persistedCount: 2))
    }

    @Test func resetClearsImportFailure() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let fake = FakeTransactionImportWriting()
        fake.setFailNextSave(with: TransactionImportError.accountNotFound)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: fake,
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.selectedAccount = account
        vm.loadCSV("date,amount,payee\n2026-05-01,25.50,Coffee Shop")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        vm.startImport(filename: "test.csv")
        await vm.waitForImport()
        #expect(!vm.isImporting)
        #expect(vm.importFailure != nil)

        vm.reset()

        #expect(vm.importFailure == nil)
    }

    @Test func loadSuggestionsPopulatesOneSuggestionPerUniquePayee() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let coffee = Category(name: "Coffee", type: .expense)
        let shopping = Category(name: "Shopping", type: .expense)
        ctx.insert(coffee)
        ctx.insert(shopping)
        try ctx.save()

        let fake = FakeCategorySuggesting(resultsByPayee: [
            "Starbucks": CategorySuggestionResult(
                suggestion: CategorySuggestion(categoryName: "Coffee", confidence: .high),
                matchedCategoryID: coffee.id
            ),
            "Amazon": CategorySuggestionResult(
                suggestion: CategorySuggestion(categoryName: "Shopping", confidence: .medium),
                matchedCategoryID: shopping.id
            ),
        ])
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            categorySuggester: fake
        )
        try vm.load()

        let csv = "date,amount,payee\n2026-05-01,6.40,Starbucks\n2026-05-02,6.40,Starbucks\n2026-05-03,34.12,Amazon"
        vm.loadCSV(csv)
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        await vm.loadSuggestions()

        #expect(vm.suggestions.count == 2)   // 2 unique payees, not 3 rows
        #expect(vm.suggestions["Starbucks"]?.suggestion.categoryName == "Coffee")
        #expect(vm.suggestions["Starbucks"]?.matchedCategoryID == coffee.id)
        #expect(vm.suggestions["Amazon"]?.suggestion.categoryName == "Shopping")
        let callCount = fake.suggestCallCount
        #expect(callCount == 2)   // one call per unique payee, not per row
    }

    @Test func loadSuggestionsExcludesIncomeCategoriesFromCandidates() async throws {
        // Regression guard for issue #66: CSV import always creates .debit transactions
        // (see TransactionImportActor), so an Income category must never be offered as
        // a suggestion candidate — otherwise a debit transaction could be attached to
        // an Income-type category with no type check anywhere in the path.
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let coffee = Category(name: "Coffee", type: .expense)
        let salary = Category(name: "Salary", type: .income)
        ctx.insert(coffee)
        ctx.insert(salary)
        try ctx.save()

        let fake = FakeCategorySuggesting()
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            categorySuggester: fake
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,6.40,Starbucks")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        await vm.loadSuggestions()

        let received = fake.lastReceivedCandidates
        #expect(received.map(\.name) == ["Coffee"])
        #expect(received.allSatisfy { $0.type == .expense })
    }

    @Test func loadSuggestionsSkipsWhenSuggesterUnavailable() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        ctx.insert(Category(name: "Coffee", type: .expense))
        try ctx.save()

        let fake = FakeCategorySuggesting(isAvailable: false)
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            categorySuggester: fake
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,6.40,Starbucks")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        await vm.loadSuggestions()

        #expect(vm.suggestions.isEmpty)
        let callCount = fake.suggestCallCount
        #expect(callCount == 0)   // silent skip — no calls made at all
    }

    @Test func setCategoryAppliesToAllRowsSharingThatPayee() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let category = Category(name: "Coffee", type: .expense)
        ctx.insert(category)
        try ctx.save()

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,6.40,Starbucks\n2026-05-02,6.40,Starbucks\n2026-05-03,34.12,Amazon")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.setCategory(categoryID: category.id, forPayee: "Starbucks")

        let starbucksRows = vm.pendingTransactions.filter { $0.payee == "Starbucks" }
        #expect(starbucksRows.allSatisfy { $0.categoryID == category.id })
        let amazonRow = vm.pendingTransactions.first { $0.payee == "Amazon" }
        #expect(amazonRow?.categoryID == nil)   // regression guard: other payees untouched
    }

    @Test func resetClearsStaleSuggestions() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let coffee = Category(name: "Coffee", type: .expense)
        ctx.insert(coffee)
        try ctx.save()

        let fake = FakeCategorySuggesting(resultsByPayee: [
            "Starbucks": CategorySuggestionResult(
                suggestion: CategorySuggestion(categoryName: "Coffee", confidence: .high),
                matchedCategoryID: coffee.id
            )
        ])
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            categorySuggester: fake
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,6.40,Starbucks")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        await vm.loadSuggestions()
        #expect(vm.suggestions["Starbucks"] != nil)

        vm.reset()

        // Regression guard: a stale payee->suggestion mapping surviving reset() would
        // render a leftover chip for a same-named payee in a brand-new session, before
        // that session's own loadSuggestions() has even run — same stale-session class
        // of bug the importGeneration mechanism elsewhere in this file guards against.
        #expect(vm.suggestions.isEmpty)
    }

    @Test func createAndAssignCategoryCreatesNewWhenNoNearDuplicate() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        ctx.insert(Category(name: "Coffee", type: .expense))
        try ctx.save()

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,34.12,Amazon")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.createAndAssignCategory(named: "Shopping", forPayee: "Amazon")

        // Staged, not yet persisted — createAndAssignCategory must not write to the
        // store until the import actually completes.
        #expect(vm.categories.map(\.name) == ["Coffee"])
        #expect(vm.pendingNewCategories.map(\.name) == ["Shopping"])
        #expect(vm.allCategories.map(\.name).sorted() == ["Coffee", "Shopping"])
        let amazonRow = vm.pendingTransactions.first { $0.payee == "Amazon" }
        let created = vm.allCategories.first { $0.name == "Shopping" }
        #expect(amazonRow?.categoryID == created?.id)
    }

    @Test func createAndAssignCategoryReusesExistingNearDuplicate() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let travel = Category(name: "Travel", type: .expense)
        ctx.insert(travel)
        try ctx.save()

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,120.00,Delta Airlines")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.createAndAssignCategory(named: "  travel  ", forPayee: "Delta Airlines")

        // Reused the existing "Travel" category instead of inserting a duplicate —
        // nothing new even staged as pending.
        #expect(vm.categories.count == 1)
        #expect(vm.pendingNewCategories.isEmpty)
        let row = vm.pendingTransactions.first { $0.payee == "Delta Airlines" }
        #expect(row?.categoryID == travel.id)
    }

    @Test func createAndAssignCategoryDoesNotReuseSameNamedCategoryOfADifferentType() async throws {
        // Regression guard for issue #66: an existing Income "Travel" (e.g. travel
        // reimbursement income) must not be reused for an AI-created Expense "Travel" —
        // createAndAssignCategory only ever creates .expense categories, so dedup must
        // be scoped to .expense, not match across types.
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let incomeTravel = Category(name: "Travel", type: .income)
        ctx.insert(incomeTravel)
        try ctx.save()

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,120.00,Delta Airlines")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.createAndAssignCategory(named: "Travel", forPayee: "Delta Airlines")

        // A new Expense "Travel" was staged — the existing Income "Travel" was not reused.
        #expect(vm.pendingNewCategories.map(\.name) == ["Travel"])
        #expect(vm.pendingNewCategories.first?.type == .expense)
        let row = vm.pendingTransactions.first { $0.payee == "Delta Airlines" }
        #expect(row?.categoryID != incomeTravel.id)
    }

    @Test func createAndAssignCategoryRejectsBlankName() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        try ctx.save()

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,34.12,Amazon")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        vm.createAndAssignCategory(named: "   ", forPayee: "Amazon")

        #expect(vm.categories.isEmpty)
        #expect(vm.pendingNewCategories.isEmpty)
        let amazonRow = vm.pendingTransactions.first { $0.payee == "Amazon" }
        #expect(amazonRow?.categoryID == nil)
    }

    @Test func createAndAssignCategoryRematchesOtherPendingSuggestions() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        try ctx.save()

        let fake = FakeCategorySuggesting(resultsByPayee: [
            "Amazon": CategorySuggestionResult(
                suggestion: CategorySuggestion(categoryName: "Shopping", confidence: .high),
                matchedCategoryID: nil
            ),
            "Target": CategorySuggestionResult(
                suggestion: CategorySuggestion(categoryName: "Shopping", confidence: .medium),
                matchedCategoryID: nil
            ),
        ])
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            categorySuggester: fake
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,34.12,Amazon\n2026-05-02,18.00,Target")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        await vm.loadSuggestions()
        #expect(vm.suggestions["Target"]?.matchedCategoryID == nil)

        vm.createAndAssignCategory(named: "Shopping", forPayee: "Amazon")

        // Target's cached suggestion now points at the category Amazon's create just
        // made — computed by re-checking cached names, not a second model call.
        let created = vm.pendingNewCategories.first { $0.name == "Shopping" }
        #expect(vm.suggestions["Target"]?.matchedCategoryID == created?.id)
        let callCount = fake.suggestCallCount
        #expect(callCount == 2)   // still just the original per-payee calls
    }

    @Test func resetDiscardsUnpersistedPendingCategories() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        try ctx.save()

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,34.12,Amazon")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        vm.createAndAssignCategory(named: "Shopping", forPayee: "Amazon")
        #expect(!vm.pendingNewCategories.isEmpty)

        vm.reset()

        #expect(vm.pendingNewCategories.isEmpty)
        // Regression guard: cancelling out of preview without importing must never
        // leave an orphan category with zero transactions sitting in the store.
        let persisted = try SwiftDataCategoryRepository(context: ctx).fetchAll()
        #expect(persisted.isEmpty)
    }

    @Test func startImportPersistsPendingCategoriesBeforeWritingTransactions() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.load()
        vm.selectedAccount = account
        vm.loadCSV("date,amount,payee\n2026-05-01,34.12,Amazon")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        vm.createAndAssignCategory(named: "Shopping", forPayee: "Amazon")

        vm.startImport(filename: "test.csv")
        await vm.waitForImport()
        #expect(!vm.isImporting)

        #expect(vm.importFailure == nil)
        let persisted = try SwiftDataCategoryRepository(context: ctx).fetchAll()
        #expect(persisted.map(\.name) == ["Shopping"])
    }

    @Test func startImportRollsBackAlreadySavedCategoriesWhenALaterSaveFails() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        let account = Account(name: "Checking", type: .checking)
        ctx.insert(account)
        try ctx.save()

        let failingCategoryRepo = FailAfterNSavesCategoryRepo(
            wrapping: SwiftDataCategoryRepository(context: ctx),
            failAfter: 1
        )
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: failingCategoryRepo
        )
        try vm.load()
        vm.selectedAccount = account
        vm.loadCSV("date,amount,payee\n2026-05-01,10.00,Amazon\n2026-05-02,20.00,Target")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)
        vm.createAndAssignCategory(named: "Shopping", forPayee: "Amazon")
        vm.createAndAssignCategory(named: "Electronics", forPayee: "Target")

        vm.startImport(filename: "test.csv")
        await vm.waitForImport()
        #expect(!vm.isImporting)

        #expect(vm.importFailure != nil)
        // Regression guard: "Shopping" saved successfully before "Electronics" failed —
        // it must be rolled back, not left behind as a permanent, unused category.
        let persisted = try SwiftDataCategoryRepository(context: ctx).fetchAll()
        #expect(persisted.isEmpty)
    }

    @Test func loadSuggestionsStopsWritingAfterResetBumpsGeneration() async throws {
        let container = try makeContainer()
        let ctx = ModelContext(container)
        try ctx.save()

        let fake = FakeCategorySuggesting(resultsByPayee: [
            "Amazon": CategorySuggestionResult(
                suggestion: CategorySuggestion(categoryName: "Shopping", confidence: .high),
                matchedCategoryID: nil
            )
        ])
        fake.setDelay(.milliseconds(200))
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            categorySuggester: fake
        )
        try vm.load()
        vm.loadCSV("date,amount,payee\n2026-05-01,34.12,Amazon")
        let mapping = ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true)
        try await vm.applyMapping(mapping)

        let loadTask = Task { await vm.loadSuggestions() }
        try await fake.waitUntilCalled(1)   // the call has captured its generation and is inside its 200ms delay
        vm.reset()   // bumps importGeneration — simulates the user dismissing the sheet
        await loadTask.value

        // Regression guard: the suggestion result that resolved after reset() must not
        // land in a session the user has since left — same class of bug the
        // importGeneration mechanism guards against for startImport() elsewhere.
        #expect(vm.suggestions.isEmpty)
    }

    // MARK: Spending or income

    private func makeSignViewModel(
        suggester: any CategorySuggesting = FakeCategorySuggesting(),
        accountType: AccountType? = nil
    ) throws -> ImportViewModel {
        let ctx = ModelContext(try makeContainer())
        let vm = ImportViewModel(
            accountRepo: SwiftDataAccountRepository(context: ctx),
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            categorySuggester: suggester
        )
        vm.selectedAccount = accountType.map { Account(name: "Import target", type: $0) }
        return vm
    }

    /// The preview shows 5 rows, but a card's guess has to see past an opening run of payments.
    @Test func spendingSignGuessReadsMoreThanThePreviewRows() throws {
        let vm = try makeSignViewModel(accountType: .creditCard)
        let payments = (1...6).map { "2026-05-0\($0),-100.00,Payment" }
        let charges = (10...19).map { "2026-05-\($0),5.00,Cafe" }

        vm.loadCSV((["date,amount,payee"] + payments + charges).joined(separator: "\n"))

        #expect(vm.csvSampleRows.count == 5)
        #expect(vm.guessedSpendingSign(amountIndex: 1) == .positive)
    }

    /// A savings file with more deposits than withdrawals must not be guessed as "spending is positive".
    @Test func spendingSignGuessFollowsTheSelectedAccount() throws {
        let vm = try makeSignViewModel(accountType: .savings)
        vm.loadCSV("2026-05-01,100.00,Deposit\n2026-05-02,100.00,Deposit\n2026-05-03,-40.00,Withdrawal")
        #expect(vm.guessedSpendingSign(amountIndex: 1) == .negative)

        vm.selectedAccount = Account(name: "Card", type: .creditCard)
        #expect(vm.guessedSpendingSign(amountIndex: 1) == .positive)

        vm.selectedAccount = nil
        #expect(vm.guessedSpendingSign(amountIndex: 1) == .negative)
    }

    @Test func spendingSignGuessFollowsTheLoadedFile() throws {
        let vm = try makeSignViewModel(accountType: .creditCard)
        vm.loadCSV("2026-05-01,-5.00,Cafe")
        #expect(vm.guessedSpendingSign(amountIndex: 1) == .negative)

        vm.loadCSV("2026-05-01,5.00,Cafe")
        #expect(vm.guessedSpendingSign(amountIndex: 1) == .positive)
    }

    /// The picker follows the guess until the user picks a value; after that, changing the account or the
    /// amount column must not silently switch it back (a card's charges would be saved as income).
    @Test func aSpendingSignPickedByHandSurvivesAccountAndColumnChanges() throws {
        let vm = try makeSignViewModel(accountType: .creditCard)
        vm.loadCSV("2026-05-01,5.00,Cafe\n2026-05-02,7.00,Cafe")
        vm.refreshSpendingSignGuess(amountIndex: 1)
        #expect(vm.spendingSign == .positive)

        vm.chooseSpendingSign(.negative)
        vm.selectedAccount = Account(name: "Other card", type: .creditCard)
        vm.refreshSpendingSignGuess(amountIndex: 1)
        vm.refreshSpendingSignGuess(amountIndex: 0)
        #expect(vm.spendingSign == .negative)

        // A new file is a new question: the guess applies again.
        vm.loadCSV("2026-05-01,5.00,Cafe")
        vm.refreshSpendingSignGuess(amountIndex: 1)
        #expect(vm.spendingSign == .positive)
    }

    /// The import sheet's view model outlives a visit to the Accounts tab; a deleted account must not stay selected.
    @Test func loadDropsASelectedAccountThatWasDeleted() throws {
        let ctx = ModelContext(try makeContainer())
        let repo = SwiftDataAccountRepository(context: ctx)
        let kept = Account(name: "Kept", type: .checking)
        let deleted = Account(name: "Deleted", type: .creditCard)
        try repo.save(kept)
        try repo.save(deleted)
        let vm = ImportViewModel(
            accountRepo: repo,
            importRecordRepo: SwiftDataImportRecordRepository(context: ctx),
            importWriter: FakeTransactionImportWriting(),
            categoryRepo: SwiftDataCategoryRepository(context: ctx),
            categorySuggester: FakeCategorySuggesting()
        )
        try vm.load()
        vm.selectedAccount = deleted

        try repo.delete(deleted)
        try vm.load()

        #expect(vm.selectedAccount === kept)
    }

    @Test func theSpendingSignGuessFollowsTheAccountUntilPickedByHand() throws {
        let vm = try makeSignViewModel(accountType: .savings)
        vm.loadCSV("2026-05-01,5.00,Deposit\n2026-05-02,7.00,Deposit")
        vm.refreshSpendingSignGuess(amountIndex: 1)
        #expect(vm.spendingSign == .negative)

        vm.selectedAccount = Account(name: "Card", type: .creditCard)
        vm.refreshSpendingSignGuess(amountIndex: 1)
        #expect(vm.spendingSign == .positive)
    }

    /// Suggestions and the category chips are for spending, so income rows stay out of both.
    @Test func incomeRowsAreNotSuggestedOrGivenASpendingCategory() async throws {
        let suggester = FakeCategorySuggesting()
        let vm = try makeSignViewModel(suggester: suggester)
        vm.loadCSV("date,amount,payee\n2026-05-01,2500.00,Payroll\n2026-05-02,-40.00,Store\n2026-05-03,15.00,Store")
        try await vm.applyMapping(ColumnMapping(dateIndex: 0, amountIndex: 1, payeeIndex: 2, hasHeader: true, spendingSign: .negative))

        await vm.loadSuggestions()
        #expect(suggester.suggestCallCount == 1)   // "Store", not "Payroll"

        let categoryID = UUID()
        vm.setCategory(categoryID: categoryID, forPayee: "Store")
        #expect(vm.pendingTransactions.map(\.categoryID) == [nil, categoryID, nil])
    }
}
