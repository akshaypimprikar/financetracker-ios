import SwiftUI

struct SettingsView: View {
    @Bindable var categoryVM: CategoryViewModel
    @State private var isPresentingAdd = false
    @State private var pendingDelete: DeleteRequest?

    private var expenseCategories: [Category] {
        categoryVM.categories.filter { $0.type == .expense }
    }
    private var incomeCategories: [Category] {
        categoryVM.categories.filter { $0.type == .income }
    }

    var body: some View {
        List {
            DeletableSection("Expense Categories", items: expenseCategories, onDelete: confirmDelete) { cat in
                Label(cat.name, systemImage: cat.icon)
            }
            DeletableSection("Income Categories", items: incomeCategories, onDelete: confirmDelete) { cat in
                Label(cat.name, systemImage: cat.icon)
            }

            if categoryVM.categories.isEmpty {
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
            AddCategorySheet(categoryVM: categoryVM)
        }
        .onAppear {
            categoryVM.attempt("Couldn't load your categories.") { try categoryVM.load() }
        }
        .deleteConfirmation($pendingDelete)
        .errorAlert($categoryVM.errorMessage)
    }

    private func confirmDelete(_ category: Category) {
        pendingDelete = categoryVM.deleteRequest(for: category)
    }
}
