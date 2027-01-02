import SwiftUI

struct AddBudgetSheet: View {
    let store: FinanceStore
    @Environment(\.dismiss) private var dismiss

    @State private var limitText = ""
    @State private var selectedCategoryID: UUID?
    @State private var isPresentingAddCategory = false
    @State private var errorMessage: String?
    @State private var categoryRefreshFailure: String?

    private var canAdd: Bool {
        selectedCategoryID != nil && AmountInput.decimal(from: limitText) != nil
    }

    private var hasUnbudgetedCategories: Bool { !store.unbudgetedCategories.isEmpty }

    var body: some View {
        NavigationStack {
            Group {
                if !hasUnbudgetedCategories {
                    emptyState
                } else {
                    Form {
                        Section {
                            Picker("Category", selection: $selectedCategoryID) {
                                Text("Select").tag(nil as UUID?)
                                ForEach(store.unbudgetedCategories) { cat in
                                    Text(cat.name).tag(cat.id as UUID?)
                                }
                            }
                            TextField("Monthly limit", text: $limitText)
                                .keyboardType(.decimalPad)
                                .accessibilityIdentifier("budget-limit-field")
                        }
                    }
                }
            }
            .navigationTitle("New Budget")
            .navigationBarTitleDisplayMode(.inline)
            .errorAlert($errorMessage)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if hasUnbudgetedCategories {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            guard let cat = store.unbudgetedCategories.first(where: { $0.id == selectedCategoryID }),
                                  let limit = AmountInput.decimal(from: limitText) else { return }
                            do {
                                try store.addBudget(category: cat, monthlyLimit: limit)
                                dismiss()
                            } catch {
                                errorMessage = "Couldn't save the budget. Try again."
                            }
                        }
                        .disabled(!canAdd)
                        .accessibilityIdentifier("add-budget-confirm")
                    }
                }
            }
        }
        .onAppear {
            selectedCategoryID = store.unbudgetedCategories.first?.id
        }
        .sheet(isPresented: $isPresentingAddCategory, onDismiss: {
            // A failed refresh after the category was saved shows here, now that the category
            // sheet is gone.
            // It takes precedence over a failed reload below: it says the category was saved, so
            // the user doesn't add it again.
            let savedMessage = categoryRefreshFailure
            categoryRefreshFailure = nil
            do {
                try store.load()
                if let savedMessage { errorMessage = savedMessage }
            } catch {
                errorMessage = savedMessage ?? "Couldn't load your categories. Try again."
            }
            selectedCategoryID = store.unbudgetedCategories.first?.id
        }) {
            AddCategorySheet(store: store, onRefreshFailure: { categoryRefreshFailure = $0 })
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Categories Yet", systemImage: "tag")
        } description: {
            Text("Add a category to set a budget for it")
        } actions: {
            Button("Add Category") { isPresentingAddCategory = true }
                .accessibilityIdentifier("add-budget-empty-add-category")
        }
    }
}
