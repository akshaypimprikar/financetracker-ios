import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var context
    let importActor: any TransactionImportWriting

    var body: some View {
        FinanceTrackerTabView(modelContext: context, importWriter: importActor)
    }
}

struct FinanceTrackerTabView: View {
    @State private var store: FinanceStore
    @State private var importVM: ImportViewModel
    @State private var selectedTab: Int
    private let modelContext: ModelContext

    /// Screenshot tooling only: `--starttab=<name>` picks the initially
    /// selected tab so each screen can be captured with a fresh launch
    /// instead of scripted UI taps. No effect when the argument is absent.
    private static func initialTab() -> Int {
        guard let arg = CommandLine.arguments.first(where: { $0.hasPrefix("--starttab=") }) else { return 0 }
        switch arg.replacingOccurrences(of: "--starttab=", with: "") {
        case "transactions": return 1
        case "budgets": return 2
        case "accounts": return 3
        case "settings": return 4
        default: return 0
        }
    }

    init(modelContext: ModelContext, importWriter: any TransactionImportWriting) {
        self.modelContext = modelContext
        let accountRepo  = SwiftDataAccountRepository(context: modelContext)
        let categoryRepo = SwiftDataCategoryRepository(context: modelContext)

        _store = State(wrappedValue: FinanceStore(
            accountRepo: accountRepo,
            transactionRepo: SwiftDataTransactionRepository(context: modelContext),
            categoryRepo: categoryRepo,
            budgetRepo: SwiftDataBudgetRepository(context: modelContext)
        ))
        _importVM = State(wrappedValue: ImportViewModel(
            accountRepo: accountRepo,
            importRecordRepo: SwiftDataImportRecordRepository(context: modelContext),
            importWriter: importWriter,
            categoryRepo: categoryRepo
        ))
        _selectedTab = State(wrappedValue: FinanceTrackerTabView.initialTab())
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                DashboardView(store: store)
            }
            .tabItem { Label("Dashboard", systemImage: "chart.bar.fill") }
            .tag(0)

            NavigationStack {
                TransactionListView(store: store, importVM: importVM)
            }
            .tabItem { Label("Transactions", systemImage: "arrow.up.arrow.down") }
            .tag(1)

            NavigationStack {
                BudgetListView(store: store)
            }
            .tabItem { Label("Budgets", systemImage: "target") }
            .tag(2)

            NavigationStack {
                AccountListView(store: store)
            }
            .tabItem { Label("Accounts", systemImage: "building.columns.fill") }
            .tag(3)

            NavigationStack {
                SettingsView(store: store)
            }
            .tabItem { Label("Settings", systemImage: "gear") }
            .tag(4)
        }
        // The one alert for a failed load or delete, and for a saved change that couldn't be re-read.
        .errorAlert($store.errorMessage)
        .task {
            // A delete can remove the account or category the import screen holds.
            store.onChange = { [importVM] in reloadImportLists(importVM) }
            store.refresh()
            reloadImportLists(importVM)
        }
        .task {
            // Saves on other contexts (the CSV import actor saves once per chunk) reach the
            // store only through this notification. Main-context saves are skipped: the store's own
            // writes reload already, and the import screen's (new categories, the import record)
            // reload when ImportSheet closes.
            await store.reloadOnSaves(NotificationCenter.default.notifications(named: ModelContext.didSave),
                                      skipping: modelContext)
        }
    }

    private func reloadImportLists(_ importVM: ImportViewModel) {
        do {
            try importVM.load()
        } catch {
            // Nothing shown while the import sheet is closed reads these lists, and ImportSheet
            // loads them again, reporting a failure, each time it opens.
        }
    }
}
