import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

/// A change that is saved stays reported as saved, even when re-reading the list afterwards
/// fails: an Add sheet left open with "Couldn't save" invites a retry that stores it twice.
/// Deletes that cascade (a category takes its budgets) tell the other screens to reload.
@Suite("Saved changes and the refresh after them")
struct SavedChangeRefreshTests {

    private let refreshFailed = "Your change was saved, but this screen couldn't be refreshed. Switch tabs to see it."

    @Test func categoryDeleteTellsTheOtherScreensToReload() throws {
        let ctx = ModelContext(try makeContainer())
        let vm = CategoryViewModel(categoryRepo: SwiftDataCategoryRepository(context: ctx))
        try vm.add(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        var calls = 0
        vm.onDeleted = { calls += 1 }

        vm.deleteRequest(for: try #require(vm.categories.first)).perform()

        #expect(calls == 1)
    }

    @Test func budgetDeleteTellsTheOtherScreensToReload() throws {
        let ctx = ModelContext(try makeContainer())
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(food)
        try ctx.save()
        let vm = BudgetViewModel(
            budgetRepo: SwiftDataBudgetRepository(context: ctx),
            transactionRepo: SwiftDataTransactionRepository(context: ctx),
            categoryRepo: SwiftDataCategoryRepository(context: ctx)
        )
        try vm.add(category: food, monthlyLimit: 300)
        var calls = 0
        vm.onDeleted = { calls += 1 }

        vm.deleteRequest(for: try #require(vm.budgets.first?.0)).perform()

        #expect(calls == 1)
    }

    @Test func anAddWhoseRefreshFailsStillCountsAsSaved() throws {
        let ctx = ModelContext(try makeContainer())
        let repo = FetchFailsAfterWriteCategoryRepository(SwiftDataCategoryRepository(context: ctx))
        let vm = CategoryViewModel(categoryRepo: repo)

        try vm.add(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)

        #expect(vm.errorMessage == refreshFailed)
        #expect(try SwiftDataCategoryRepository(context: ctx).fetchAll().map(\.name) == ["Food"])
    }

    @Test func aDeleteWhoseRefreshFailsSaysItWasSavedAndDropsTheRow() throws {
        let ctx = ModelContext(try makeContainer())
        let repo = FetchFailsAfterWriteCategoryRepository(SwiftDataCategoryRepository(context: ctx))
        let vm = CategoryViewModel(categoryRepo: repo)
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(food)
        try ctx.save()
        try vm.load()
        var calls = 0
        vm.onDeleted = { calls += 1 }

        vm.deleteRequest(for: food).perform()

        #expect(vm.errorMessage == refreshFailed)
        #expect(vm.categories.isEmpty)
        #expect(calls == 1)
    }
}

/// Reads fine until the first save or delete, then every `fetchAll` throws.
private final class FetchFailsAfterWriteCategoryRepository: CategoryRepositoryProtocol {
    struct FetchFailed: Error {}
    private let base: SwiftDataCategoryRepository
    private var wrote = false
    init(_ base: SwiftDataCategoryRepository) { self.base = base }
    func fetchAll() throws -> [FinanceTracker.Category] {
        if wrote { throw FetchFailed() }
        return try base.fetchAll()
    }
    func fetch(id: UUID) throws -> FinanceTracker.Category? { try base.fetch(id: id) }
    func save(_ category: FinanceTracker.Category) throws {
        try base.save(category)
        wrote = true
    }
    func delete(_ category: FinanceTracker.Category) throws {
        try base.delete(category)
        wrote = true
    }
}
