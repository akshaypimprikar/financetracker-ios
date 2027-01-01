import Foundation
import Observation

enum ImportStep: Equatable {
    case filePicker, columnMapping, preview
}

enum ImportFailure: Equatable {
    /// Some chunks failed. `persistedCount` transactions from the chunks that
    /// completed before the failure are already durably saved; a best-effort
    /// `ImportRecord` was written for that partial count so there's an audit
    /// trail even for an incomplete import.
    case partiallyFailed(persistedCount: Int)
    /// Every transaction was successfully persisted, but the bookkeeping `ImportRecord`
    /// itself failed to save. No transaction data was lost.
    case recordSaveFailed(persistedCount: Int)
    /// `applyMapping()` failed before any transaction was parsed or persisted — most
    /// commonly `existingHashes()` failing to fetch. No data was written either way.
    case mappingFailed
    /// `load()` failed while opening the sheet (fetching accounts/categories) — the
    /// sheet has nothing to show until it's retried.
    case loadFailed
    /// The picked file couldn't be opened or read as text. Nothing was parsed.
    case fileUnreadable
}

@Observable
final class ImportViewModel {
    private(set) var step: ImportStep = .filePicker
    private(set) var rawCSVText: String = ""
    private(set) var csvSampleRows: [[String]] = []
    /// More rows than the preview shows, for `guessedSpendingSign`: on a card statement the first few can all be payments.
    private var signSampleRows: [[String]] = []
    /// The "Spending is shown as" picker's value: the guess until the user picks one.
    private(set) var spendingSign: SpendingSign = .negative
    private var spendingSignPickedByUser = false
    private(set) var pendingTransactions: [ParsedTransaction] = []
    private(set) var skippedCount: Int = 0
    private(set) var accounts: [Account] = []
    private(set) var progress: Double = 0
    private(set) var importFailure: ImportFailure?
    private(set) var categories: [Category] = []
    /// Categories created via `createAndAssignCategory` during this preview session but
    /// not yet persisted — only written to `categoryRepo` if `startImport()` actually
    /// succeeds, so cancelling the sheet without importing never leaves an orphan
    /// category with zero transactions sitting in the store.
    private(set) var pendingNewCategories: [Category] = []
    private(set) var suggestions: [String: CategorySuggestionResult] = [:]   // keyed by payee
    /// Existing + this-session's not-yet-persisted categories — the full set a chip's
    /// `Menu` or a confirmed-chip lookup should consider, since a category the user just
    /// tapped "Create" on must behave like any other pickable category immediately,
    /// even before it's actually saved.
    var allCategories: [Category] { categories + pendingNewCategories }
    var isImporting: Bool { importTask != nil }
    var selectedAccount: Account?
    /// Explicit completion signal for the View to dismiss on — not inferred from
    /// `step`, since `step` returning to `.filePicker` is also the initial state
    /// and would overload a future "start over" affordance with silent auto-dismiss.
    var onImportCompleted: (() -> Void)?

    private let accountRepo: any AccountRepositoryProtocol
    private let importRecordRepo: any ImportRecordRepositoryProtocol
    private let importService: CSVImportService
    private let importWriter: any TransactionImportWriting
    private let categoryRepo: any CategoryRepositoryProtocol
    private let categorySuggester: any CategorySuggesting
    private let chunkSize: Int
    private var importTask: Task<Void, Error>?
    /// Bumped by every `startImport()` and `reset()`. A task's completion handlers
    /// (catch/success blocks) compare their captured generation against the current
    /// one before mutating any state the user could currently be looking at — so a
    /// stale, still-unwinding task from a prior session can't clobber a session the
    /// user has since started fresh (e.g. cancel, then immediately load a new CSV).
    /// Writing the best-effort audit ImportRecord is NOT gated by this — persisting
    /// an accurate record of what actually landed in the store matters regardless of
    /// which session is currently on screen.
    private var importGeneration = 0
    /// Bumped by every `loadCSV()`, `applyMapping()` and `reset()`, so a background parse whose
    /// file, mapping or session has since changed (cancel, a new file, a second tap) writes nothing
    /// and throws `CancellationError`, which tells the caller not to run its success path.
    private var mappingGeneration = 0
    private static let previewCharacterLimit = 64 * 1024
    private static let previewRowLimit = 5
    private static let signSampleRowLimit = 200

    init(
        accountRepo: any AccountRepositoryProtocol,
        importRecordRepo: any ImportRecordRepositoryProtocol,
        importWriter: any TransactionImportWriting,
        categoryRepo: any CategoryRepositoryProtocol,
        categorySuggester: any CategorySuggesting = FoundationModelsCategorySuggester(),
        importService: CSVImportService = CSVImportService(),
        chunkSize: Int = 300
    ) {
        self.accountRepo = accountRepo
        self.importRecordRepo = importRecordRepo
        self.importWriter = importWriter
        self.categoryRepo = categoryRepo
        self.categorySuggester = categorySuggester
        self.importService = importService
        self.chunkSize = chunkSize
    }

    func load() throws {
        accounts = try accountRepo.fetchAll()
        // An account deleted since the last load must not stay selected: reading a deleted model traps.
        if let selected = selectedAccount, !accounts.contains(where: { $0 === selected }) { selectedAccount = nil }
        if selectedAccount == nil { selectedAccount = accounts.first }
        categories = try categoryRepo.fetchAll()
    }

    func loadCSV(_ text: String) {
        mappingGeneration += 1
        rawCSVText = text
        // The preview reads only the start of the file, so an unclosed quote can't make it scan
        // the whole file on the main actor.
        signSampleRows = CSVImportService.rows(
            from: String(text.prefix(Self.previewCharacterLimit)),
            limit: Self.signSampleRowLimit
        )
        csvSampleRows = Array(signSampleRows.prefix(Self.previewRowLimit))
        spendingSignPickedByUser = false
        step = .columnMapping
    }

    /// The preselected value for the "Spending is shown as" picker, for the selected account.
    func guessedSpendingSign(amountIndex: Int) -> SpendingSign {
        CSVImportService.guessSpendingSign(
            rows: signSampleRows,
            amountIndex: amountIndex,
            isLiability: selectedAccount?.type.isLiability ?? false
        )
    }

    /// Sets the picker to the guess, unless the user already picked a value for this file: changing the
    /// account or the amount column must not silently switch their choice back.
    func refreshSpendingSignGuess(amountIndex: Int) {
        guard !spendingSignPickedByUser else { return }
        spendingSign = guessedSpendingSign(amountIndex: amountIndex)
    }

    func chooseSpendingSign(_ sign: SpendingSign) {
        spendingSign = sign
        spendingSignPickedByUser = true
    }

    func applyMapping(_ mapping: ColumnMapping) async throws {
        mappingGeneration += 1
        let generation = mappingGeneration
        let parsed: [ParsedTransaction]
        let existingHashes: Set<String>
        do {
            parsed = try await importService.parseInBackground(csv: rawCSVText, mapping: mapping)
            existingHashes = try await importWriter.existingHashes()
        } catch {
            guard generation == mappingGeneration else { throw CancellationError() }
            throw error
        }
        guard generation == mappingGeneration else { throw CancellationError() }
        let deduped = importService.deduplicated(parsed: parsed, existingHashes: existingHashes)
        pendingTransactions = deduped
        skippedCount = parsed.count - deduped.count
        step = .preview
    }

    /// Sets the mapping-failure alert state. The View's `Task` calls this from its
    /// own `catch` rather than `applyMapping()` catching internally, so the throwing
    /// contract callers already rely on (tests assert success via `try await`) stays
    /// unchanged — only the View's previously-silent `try?` swallow is fixed.
    func markMappingFailed() {
        importFailure = .mappingFailed
    }

    /// Same rationale as `markMappingFailed()`: `load()` keeps throwing unchanged,
    /// the caller's own `catch` (e.g. the sheet's `onAppear`) calls this instead of
    /// silently dropping the error via `try?`.
    func markLoadFailed() {
        importFailure = .loadFailed
    }

    func markFileUnreadable() {
        importFailure = .fileUnreadable
    }

    func loadSuggestions() async {
        // No !categories.isEmpty guard here — a brand-new user's first CSV import
        // routinely has zero existing categories, and the model must still be able
        // to propose a brand-new one rather than going silent. That's now the
        // primary path (no default categories are ever seeded), not an edge case.
        guard categorySuggester.isAvailable else { return }
        // Captured so a dismiss-then-reopen (reset() bumps importGeneration) stops
        // this loop from writing suggestions into a session the user has since left —
        // same stale-task guard startImport() uses, needed here because this call
        // isn't wrapped in a tracked/cancellable Task the way startImport()'s is.
        let generation = importGeneration
        // Only spending rows get suggestions (`uniquePayees` below), so an Income category
        // is never a valid one: it's excluded from the candidate list rather than relying solely on the type-scoped
        // match check downstream to keep it from being wrongly attached.
        let candidates = categories
            .filter { $0.type == .expense }
            .map { CategoryCandidate(id: $0.id, name: $0.name, type: $0.type) }
        let uniquePayees = Set(pendingTransactions.filter { $0.type == .debit }.map(\.payee))
        for payee in uniquePayees {
            if let result = await categorySuggester.suggestCategory(payee: payee, candidates: candidates) {
                guard generation == importGeneration else { return }
                suggestions[payee] = result
            }
        }
    }

    /// Spending rows only: the chips offer spending categories, and a payee can also have a refund row.
    func setCategory(categoryID: UUID, forPayee payee: String) {
        for index in pendingTransactions.indices
        where pendingTransactions[index].payee == payee && pendingTransactions[index].type == .debit {
            pendingTransactions[index].categoryID = categoryID
        }
    }

    /// Creates a category from the model's proposed name (or reuses an existing
    /// near-duplicate instead of inserting a second one — see CategoryNameMatching),
    /// assigns it to this payee's rows, then re-checks every other still-unconfirmed
    /// cached suggestion against the updated category list. The rematch is cheap pure
    /// string comparison, not a new model call — it exists because loadSuggestions()
    /// computes suggestions for a whole CSV in one batch, before the user has tapped
    /// anything, so two payees can independently propose the same new category name.
    ///
    /// A newly created category is NOT persisted here — only staged in
    /// `pendingNewCategories` — so cancelling out of preview without importing never
    /// leaves a real, unused category behind. `startImport()` persists it for real.
    func createAndAssignCategory(named name: String, forPayee payee: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let category: Category
        if let existing = allCategories.first(where: {
            CategoryNameMatching.isNearDuplicate($0.name, $0.type, trimmed, .expense)
        }) {
            category = existing
        } else {
            category = Category(name: trimmed, type: .expense)
            pendingNewCategories.append(category)
        }
        setCategory(categoryID: category.id, forPayee: payee)
        rematchPendingSuggestions(against: category)
    }

    private func rematchPendingSuggestions(against category: Category) {
        for (payee, result) in suggestions where result.matchedCategoryID == nil {
            guard CategoryNameMatching.isNearDuplicate(
                category.name, category.type, result.suggestion.categoryName, .expense
            ) else { continue }
            suggestions[payee] = CategorySuggestionResult(suggestion: result.suggestion, matchedCategoryID: category.id)
        }
    }

    func startImport(filename: String = "import.csv") {
        guard !isImporting, let account = selectedAccount, !pendingTransactions.isEmpty else { return }
        let accountID = account.id
        let items = pendingTransactions
        // Captured into a local so each chunk's child task only holds this
        // Sendable protocol existential, not the whole ImportViewModel via `self`.
        let writer = importWriter

        importGeneration += 1
        let generation = importGeneration
        progress = 0
        importFailure = nil

        importTask = Task {
            defer { importTask = nil }

            // Persist this session's staged categories before any chunk writes a
            // transaction referencing one by id — TransactionImportActor resolves
            // categoryID against the store directly, so an unsaved category would
            // otherwise silently resolve to nil (transaction saved uncategorized).
            var savedCategories: [Category] = []
            do {
                for category in pendingNewCategories {
                    try categoryRepo.save(category)
                    savedCategories.append(category)
                }
            } catch {
                // Roll back whatever did persist before the failure — an all-or-nothing
                // guarantee for this session's staged categories, matching the same
                // "no orphan category" invariant a plain cancel already upholds. Without
                // this, a failure on the Nth of N saves would leave the first N-1 as
                // real, permanent categories with zero transactions and zero budget.
                for category in savedCategories {
                    try? categoryRepo.delete(category)
                }
                guard generation == self.importGeneration else { return }
                clearCurrentAttempt()
                importFailure = .partiallyFailed(persistedCount: 0)
                return
            }
            categories.append(contentsOf: pendingNewCategories)
            pendingNewCategories = []

            let chunks = items.chunked(into: chunkSize)
            var completed = 0

            do {
                try await withThrowingTaskGroup(of: Int.self) { group in
                    for (index, chunk) in chunks.enumerated() {
                        group.addTask(name: "CSV import chunk \(index)") {
                            try await writer.save(chunk: chunk, accountID: accountID)
                            return chunk.count
                        }
                    }
                    for try await count in group {
                        completed += count
                        guard generation == self.importGeneration else { continue }
                        self.progress = Double(completed) / Double(items.count)
                    }
                }
            } catch {
                // Some chunks may already be persisted (cancellation or a mid-run
                // failure both land here). Write a best-effort ImportRecord for
                // what actually landed so a partial import still has an audit
                // trail — unconditionally, since this is a data-safety concern
                // independent of which session is currently displayed.
                if completed > 0 {
                    try? importRecordRepo.save(ImportRecord(filename: filename, transactionCount: completed))
                }
                guard generation == importGeneration else { return }
                clearCurrentAttempt()
                // A user-initiated cancel (toolbar Cancel bumps the generation and
                // calls reset() itself, so this branch is for the in-preview "Cancel
                // Import" button, which doesn't) isn't a failure to alert about.
                if !(error is CancellationError) {
                    importFailure = .partiallyFailed(persistedCount: completed)
                }
                return
            }

            do {
                let record = ImportRecord(filename: filename, transactionCount: items.count)
                try importRecordRepo.save(record)
            } catch {
                // Every transaction is already durably persisted — only the
                // bookkeeping record failed. Don't fold this into the chunk-failure
                // path above: the data isn't missing, and a fresh applyMapping()
                // dedup pass would otherwise silently swallow it with no signal
                // that the import actually succeeded.
                guard generation == importGeneration else { return }
                importFailure = .recordSaveFailed(persistedCount: items.count)
                return
            }

            guard generation == importGeneration else { return }
            reset()
            onImportCompleted?()
        }
    }

    func cancelImport() {
        importTask?.cancel()
    }

    /// Suspends until the in-flight import (if any) has fully finished, including its
    /// `defer` that clears `isImporting`. Lets a caller (tests) wait on the actual task
    /// instead of polling `isImporting` against a wall-clock deadline. Captures the
    /// current task, so it also waits out a cancelled task from a session that
    /// `reset()` has already left.
    func waitForImport() async {
        _ = await importTask?.result
    }

    func reset() {
        importGeneration += 1
        mappingGeneration += 1
        step = .filePicker
        rawCSVText = ""
        csvSampleRows = []
        signSampleRows = []
        spendingSignPickedByUser = false
        clearCurrentAttempt()
        importFailure = nil
    }

    private func clearCurrentAttempt() {
        pendingTransactions = []
        skippedCount = 0
        progress = 0
        suggestions = [:]
        pendingNewCategories = []
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
