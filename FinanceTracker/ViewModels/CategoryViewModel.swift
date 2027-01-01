import Foundation
import Observation

@Observable
final class CategoryViewModel: ShowsErrors {
    var errorMessage: String?
    /// Runs after a delete is saved: the delete takes the category's budgets, which other screens still hold.
    @ObservationIgnored var onDeleted: (() -> Void)?
    private(set) var categories: [Category] = []

    private let categoryRepo: any CategoryRepositoryProtocol

    init(categoryRepo: any CategoryRepositoryProtocol) {
        self.categoryRepo = categoryRepo
    }

    func load() throws {
        categories = try categoryRepo.fetchAll()
    }

    func add(name: String, icon: String, colorHex: String, type: CategoryType) throws {
        let category = Category(name: name, icon: icon, colorHex: colorHex, type: type)
        try categoryRepo.save(category)
        refreshAfterSave { try load() }
    }

    /// Deleting a category cascades to its budgets and clears it from its transactions.
    func deleteRequest(for category: Category) -> DeleteRequest {
        DeleteRequest(
            title: "Delete “\(category.name)”?",
            message: "Its budgets will be deleted, and its transactions will become uncategorized. This can't be undone.",
            perform: { [self] in attempt("Couldn't delete the category.") { try delete(category) } }
        )
    }

    func delete(_ category: Category) throws {
        try categoryRepo.delete(category)
        defer { onDeleted?() }
        if !refreshAfterSave({ try load() }) {
            categories.removeAll { $0 === category }
        }
    }

    func findNearDuplicate(named name: String, type: CategoryType) -> Category? {
        categories.first { CategoryNameMatching.isNearDuplicate($0.name, $0.type, name, type) }
    }
}
