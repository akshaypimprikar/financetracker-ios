import Foundation
import Observation

@Observable
final class CategoryViewModel: ShowsErrors {
    var errorMessage: String?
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
        try load()
    }

    /// Deleting a category cascades to its budgets and clears it from its transactions.
    func deleteRequest(for category: Category) -> DeleteRequest {
        DeleteRequest(
            title: "Delete “\(category.name)”?",
            message: "Its budgets will be deleted, and its transactions will become uncategorized.",
            perform: { [self] in attempt("Couldn't delete the category.") { try delete(category) } }
        )
    }

    func delete(_ category: Category) throws {
        try categoryRepo.delete(category)
        try load()
    }

    func findNearDuplicate(named name: String, type: CategoryType) -> Category? {
        categories.first { CategoryNameMatching.isNearDuplicate($0.name, $0.type, name, type) }
    }
}
