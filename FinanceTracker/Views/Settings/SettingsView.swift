import SwiftUI

struct SettingsView: View {
    let store: FinanceStore
    @State private var isPresentingAdd = false
    @State private var pendingDelete: DeleteRequest?

    private var expenseCategories: [Category] {
        store.categories.filter { $0.type == .expense }
    }
    private var incomeCategories: [Category] {
        store.categories.filter { $0.type == .income }
    }

    var body: some View {
        List {
            DeletableSection("Expense Categories", items: expenseCategories, onDelete: confirmDelete) { cat in
                Label(cat.name, systemImage: cat.icon)
            }
            DeletableSection("Income Categories", items: incomeCategories, onDelete: confirmDelete) { cat in
                Label(cat.name, systemImage: cat.icon)
            }

            if store.categories.isEmpty {
                ContentUnavailableView(
                    "No Categories",
                    systemImage: "tag",
                    description: Text("Tap + to add a category")
                )
            }
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add", systemImage: "plus") { isPresentingAdd = true }
                    .accessibilityIdentifier("add-category-button")
            }
        }
        .sheet(isPresented: $isPresentingAdd) {
            AddCategorySheet(store: store)
        }
        .onAppear { store.refresh() }
        .deleteConfirmation($pendingDelete)
    }

    private func confirmDelete(_ category: Category) {
        pendingDelete = store.deleteRequest(for: category)
    }
}
