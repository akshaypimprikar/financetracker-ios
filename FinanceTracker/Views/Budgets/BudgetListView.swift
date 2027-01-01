import SwiftUI

struct BudgetListView: View {
    private static let monthChangeDebounce: Duration = .milliseconds(150)

    @Bindable var viewModel: BudgetViewModel
    @Bindable var categoryVM: CategoryViewModel
    @State private var isPresentingAdd = false
    @State private var loadTask: Task<Void, Never>?
    @State private var pendingDelete: DeleteRequest?

    var body: some View {
        List {
            Section {
                DatePicker(
                    "Month",
                    selection: $viewModel.selectedMonth,
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .onChange(of: viewModel.selectedMonth) {
                    loadTask?.cancel()
                    loadTask = Task {
                        try? await Task.sleep(for: Self.monthChangeDebounce)
                        guard !Task.isCancelled else { return }
                        loadBudgets()
                    }
                }
            }

            if viewModel.budgets.isEmpty {
                ContentUnavailableView(
                    "No Budgets",
                    systemImage: "target",
                    description: Text("Tap + to set a budget for a category")
                )
            } else {
                DeletableSection(title: "This month", items: viewModel.budgets, id: \.0.id,
                                 onDelete: { pendingDelete = viewModel.deleteRequest(for: $0.0) }) { item in
                    NavigationLink {
                        BudgetDetailView(budget: item.0, progress: item.1, viewModel: viewModel)
                    } label: {
                        BudgetRow(budget: item.0, progress: item.1, currency: viewModel.currency)
                    }
                }
            }
        }
        .navigationTitle("Budgets")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add", systemImage: "plus") { isPresentingAdd = true }
                    .accessibilityIdentifier("add-budget-button")
            }
        }
        .sheet(isPresented: $isPresentingAdd) {
            AddBudgetSheet(viewModel: viewModel, categoryVM: categoryVM)
        }
        .onAppear { loadBudgets() }
        .onDisappear { loadTask?.cancel() }
        .deleteConfirmation($pendingDelete)
        .errorAlert($viewModel.errorMessage)
    }

    /// Shared by the debounced month-change reload and the initial `onAppear` load.
    private func loadBudgets() {
        viewModel.attempt("Couldn't load your budgets.") { try viewModel.load() }
    }
}

private struct BudgetRow: View {
    let budget: Budget
    let progress: BudgetProgress
    let currency: String

    var body: some View {
        // A row SwiftUI keeps alive can redraw after a category delete takes its budget.
        if !budget.isRemovedFromStore {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.rowSpacing) {
            HStack {
                Label(budget.category.name, systemImage: budget.category.icon)
                    .font(.subheadline.bold())
                Spacer()
                Text(progress.spent, format: .currency(code: currency))
                    .bold()
                    .foregroundStyle(progress.isOverBudget ? Theme.Colors.destructive : .primary)
                Text("/ \(progress.limit.formatted(.currency(code: currency)))")
                    .font(Theme.Typography.rowSubtitle)
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: min(progress.percentUsed, 1.0))
                .tint(progress.isOverBudget ? Theme.Colors.destructive : (Color(hex: budget.category.colorHex) ?? Theme.Colors.primaryInteractive))
        }
        .padding(.vertical, Theme.Spacing.compact)
    }
}
