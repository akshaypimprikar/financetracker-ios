import SwiftUI
import UniformTypeIdentifiers

struct ImportSheet: View {
    @Bindable var viewModel: ImportViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var isPickingFile = false
    @State private var dateColIndex = 0
    @State private var amountColIndex = 1
    @State private var payeeColIndex = 2
    @State private var hasHeader = true

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.step {
                case .filePicker:    filePickerStep
                case .columnMapping: columnMappingStep
                case .preview:       previewStep
                }
            }
            .navigationTitle(stepTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        viewModel.cancelImport()
                        viewModel.reset()
                        dismiss()
                    }
                    .accessibilityIdentifier("import-cancel-toolbar-button")
                }
            }
        }
        .fileImporter(
            isPresented: $isPickingFile,
            allowedContentTypes: [.commaSeparatedText, .plainText]
        ) { result in
            switch result {
            case .failure(let error as CocoaError) where error.code == .userCancelled:
                return
            case .failure:
                viewModel.markFileUnreadable()
            case .success(let url):
                // A file outside the app's sandbox needs security-scoped access; one inside reads without it.
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    viewModel.loadCSV(try String(contentsOf: url, encoding: .utf8))
                } catch {
                    viewModel.markFileUnreadable()
                }
            }
        }
        .onAppear {
            viewModel.onImportCompleted = { dismiss() }
            // Re-fetch categories/accounts every time this sheet opens, not just once
            // at app launch — otherwise a category added in Settings (or by a prior
            // import session) wouldn't show up here until an app relaunch.
            do {
                try viewModel.load()
            } catch {
                viewModel.markLoadFailed()
            }
        }
        .onDisappear {
            // Same cleanup as the toolbar Cancel button — swipe-to-dismiss shouldn't
            // leave step/pendingTransactions stale for the next time this sheet opens.
            viewModel.cancelImport()
            viewModel.reset()
        }
        .alert(
            "Import Problem",
            isPresented: Binding(
                get: { viewModel.importFailure != nil },
                set: { isPresented in
                    if !isPresented { viewModel.reset() }
                }
            ),
            presenting: viewModel.importFailure
        ) { _ in
            Button("OK") { }
        } message: { failure in
            Text(failureMessage(for: failure))
        }
    }

    private func failureMessage(for failure: ImportFailure) -> String {
        switch failure {
        case .partiallyFailed(let count):
            return count > 0
                ? "\(pluralized(count)) were imported before an error occurred. The rest were not imported — you can try again."
                : "The import could not be completed. No transactions were imported."
        case .recordSaveFailed(let count):
            return "All \(pluralized(count)) were imported successfully, but the import summary couldn't be saved."
        case .mappingFailed:
            return "The file couldn't be read with this column mapping. Check that the columns match your CSV and try again."
        case .loadFailed:
            return "Your accounts and categories couldn't be loaded. Close and reopen to try again."
        case .fileUnreadable:
            return "This file couldn't be read. Choose a CSV file exported from your bank."
        }
    }

    private func pluralized(_ count: Int) -> String {
        "\(count) transaction\(count == 1 ? "" : "s")"
    }

    private enum ChipState {
        case confirmed(categoryName: String)
        case suggested(text: String, sparkleOpacity: Double, matchedCategoryID: UUID?)
    }

    private func chipState(for tx: ParsedTransaction) -> ChipState? {
        guard tx.type == .debit else { return nil }
        if let categoryID = tx.categoryID,
           let category = viewModel.allCategories.first(where: { $0.id == categoryID }) {
            return .confirmed(categoryName: category.name)
        }
        if let result = viewModel.suggestions[tx.payee] {
            return .suggested(
                text: result.suggestion.categoryName,
                sparkleOpacity: opacity(for: result.suggestion.confidence),
                matchedCategoryID: result.matchedCategoryID
            )
        }
        return nil
    }

    @ViewBuilder
    private func categoryChip(for tx: ParsedTransaction) -> some View {
        if let state = chipState(for: tx) {
            Group {
                switch state {
                case .confirmed(let name):
                    categoryMenu(for: tx, highlighted: nil, proposedName: nil) {
                        chipLabel(text: name, sparkleOpacity: nil)
                    }
                case .suggested(let text, let sparkleOpacity, let matchedID):
                    categoryMenu(
                        for: tx,
                        highlighted: matchedID.map { (id: $0, opacity: sparkleOpacity) },
                        proposedName: matchedID == nil ? text : nil
                    ) {
                        chipLabel(text: text, sparkleOpacity: sparkleOpacity)
                    }
                }
            }
            .accessibilityIdentifier("import-category-chip-\(tx.importHash)")
        }
    }

    private func chipLabel(text: String, sparkleOpacity: Double?) -> some View {
        HStack(spacing: Theme.Spacing.tight) {
            if let sparkleOpacity {
                Image(systemName: "sparkle")
                    .opacity(sparkleOpacity)
            }
            Text(text)
                .font(Theme.Typography.chipLabel)
        }
        .padding(.horizontal, Theme.Spacing.contentSpacing)
        .padding(.vertical, Theme.Spacing.compact)
        .background(Theme.Chips.suggestionBackground)
        .foregroundStyle(Theme.Colors.primaryInteractive)
        .clipShape(Capsule())
    }

    @ViewBuilder
    private func categoryMenu<Content: View>(
        for tx: ParsedTransaction,
        highlighted: (id: UUID, opacity: Double)?,
        proposedName: String?,
        @ViewBuilder label: () -> Content
    ) -> some View {
        Menu {
            if let proposedName {
                Button {
                    viewModel.createAndAssignCategory(named: proposedName, forPayee: tx.payee)
                } label: {
                    Label("Create '\(proposedName)'", systemImage: "plus")
                }
            }
            ForEach(viewModel.allCategories) { category in
                Button {
                    viewModel.setCategory(categoryID: category.id, forPayee: tx.payee)
                } label: {
                    categoryMenuRowLabel(
                        category: category,
                        sparkleOpacity: category.id == highlighted?.id ? highlighted?.opacity : nil
                    )
                }
            }
        } label: {
            label()
        }
    }

    @ViewBuilder
    private func categoryMenuRowLabel(category: Category, sparkleOpacity: Double?) -> some View {
        if let sparkleOpacity {
            HStack(spacing: Theme.Spacing.tight) {
                Image(systemName: "sparkle").opacity(sparkleOpacity)
                Text(category.name)
            }
        } else {
            Text(category.name)
        }
    }

    private func opacity(for confidence: CategorySuggestion.Confidence) -> Double {
        switch confidence {
        case .high:   Theme.Chips.confidenceHigh
        case .medium: Theme.Chips.confidenceMedium
        case .low:    Theme.Chips.confidenceLow
        }
    }

    private var stepTitle: String {
        switch viewModel.step {
        case .filePicker:    "Import CSV"
        case .columnMapping: "Map Columns"
        case .preview:       "Review Import"
        }
    }

    // MARK: Step 1 — File picker

    private var filePickerStep: some View {
        VStack(spacing: Theme.Spacing.sheetSpacing) {
            Spacer()
            Image(systemName: "doc.text")
                .font(.system(size: 72))
                .foregroundStyle(Theme.Colors.primaryInteractive)
            Text("Choose a CSV file to import")
                .font(Theme.Typography.sectionHeader)
            Text("Supported: comma- or semicolon-delimited, any column order")
                .font(Theme.Typography.rowSubtitle)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Button("Choose File") { isPickingFile = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("import-choose-file-button")
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding()
    }

    // MARK: Step 2 — Column mapping

    private var columnMappingStep: some View {
        Form {
            Section("Column Positions (0-based)") {
                Stepper("Date: column \(dateColIndex)",
                        value: $dateColIndex, in: 0...20)
                Stepper("Amount: column \(amountColIndex)",
                        value: $amountColIndex, in: 0...20)
                Stepper("Payee: column \(payeeColIndex)",
                        value: $payeeColIndex, in: 0...20)
                Toggle("First row is header", isOn: $hasHeader)
            }

            Section("Import into account") {
                if viewModel.accounts.isEmpty {
                    Text("No accounts yet. Add one in the Accounts tab first.")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Account", selection: $viewModel.selectedAccount) {
                        ForEach(viewModel.accounts) { account in
                            Text(account.name).tag(account as Account?)
                        }
                    }
                    .accessibilityIdentifier("import-account-picker")
                }
            }

            Section {
                Picker("Spending is shown as", selection: Binding(
                    get: { viewModel.spendingSign },
                    set: { viewModel.chooseSpendingSign($0) }
                )) {
                    Text("Negative (-40.00)").tag(SpendingSign.negative)
                    Text("Positive (40.00)").tag(SpendingSign.positive)
                }
                .accessibilityIdentifier("import-spending-sign-picker")
            } footer: {
                Text("Guessed from the account (and, for a credit card, your file). Rows with the other sign are imported as income, shown in green in the next step.")
            }

            if !viewModel.csvSampleRows.isEmpty {
                Section("File preview (first rows)") {
                    ForEach(Array(viewModel.csvSampleRows.prefix(4).enumerated()), id: \.offset) { _, row in
                        Text(row.enumerated().map { "\($0.offset):\($0.element)" }.joined(separator: "  "))
                            .font(Theme.Typography.code)
                            .lineLimit(1)
                    }
                }
            }

            Section {
                Button("Parse & Preview") {
                    let mapping = ColumnMapping(
                        dateIndex: dateColIndex,
                        amountIndex: amountColIndex,
                        payeeIndex: payeeColIndex,
                        hasHeader: hasHeader,
                        spendingSign: viewModel.spendingSign
                    )
                    Task {
                        do {
                            try await viewModel.applyMapping(mapping)
                            // Only on success — on failure, pendingTransactions still
                            // holds a prior attempt's (or nothing's) rows, and running
                            // the on-device suggester over stale data wastes a model
                            // call per unique payee for nothing the user asked for.
                            await viewModel.loadSuggestions()
                        } catch is CancellationError {
                            // A newer tap, file or reset superseded this parse; that one owns the UI.
                        } catch {
                            viewModel.markMappingFailed()
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("import-parse-preview-button")
            }
        }
        // `initial` covers a newly loaded file, because this step's view is rebuilt for it.
        .onChange(of: amountColIndex, initial: true) {
            viewModel.refreshSpendingSignGuess(amountIndex: amountColIndex)
        }
        .onChange(of: viewModel.selectedAccount?.id) {
            viewModel.refreshSpendingSignGuess(amountIndex: amountColIndex)
        }
    }

    // MARK: Step 3 — Preview & confirm

    private var previewStep: some View {
        List {
            Section {
                HStack {
                    Text("New transactions")
                    Spacer()
                    Text("\(viewModel.pendingTransactions.count)")
                        .bold()
                        .foregroundStyle(Theme.Colors.positive)
                }
                HStack {
                    Text("Skipped (duplicates)")
                    Spacer()
                    Text("\(viewModel.skippedCount)")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Import into account") {
                Text(viewModel.selectedAccount?.name ?? "None")
            }

            if !viewModel.pendingTransactions.isEmpty {
                Section("Transactions to import") {
                    // Keyed by position: a same-day purchase and refund with the same payee and amount share an
                    // importHash (it ignores the sign) but show different types.
                    ForEach(Array(viewModel.pendingTransactions.enumerated()), id: \.offset) { _, tx in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tx.payee)
                                Text(tx.date,
                                     format: .dateTime.month(.abbreviated).day().year())
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: Theme.Spacing.tight) {
                                categoryChip(for: tx)
                                Text(tx.amount, format: .currency(code: viewModel.selectedAccount?.currency ?? Locale.current.currency?.identifier ?? "USD"))
                                    .foregroundStyle(tx.type == .credit ? Theme.Colors.positive : .primary)
                            }
                        }
                    }
                }
            }

            Section {
                if viewModel.isImporting {
                    VStack(spacing: Theme.Spacing.sheetSpacing) {
                        ProgressView(value: viewModel.progress)
                            .tint(Theme.Colors.primaryInteractive)
                            .accessibilityIdentifier("import-progress-bar")
                        Button("Cancel Import") {
                            viewModel.cancelImport()
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("import-cancel-button")
                    }
                } else {
                    Button("Import \(viewModel.pendingTransactions.count) Transactions") {
                        viewModel.startImport()
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(viewModel.pendingTransactions.isEmpty ||
                              viewModel.selectedAccount == nil)
                    .accessibilityIdentifier("import-confirm-button")
                }
            }
        }
    }
}
