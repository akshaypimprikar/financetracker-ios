import Foundation
import Testing
import SwiftData
@testable import FinanceTracker

@Suite("Budget.isRemovedFromStore")
struct BudgetRemovedFromStoreTests {

    @Test func savedBudgetIsNotRemoved() throws {
        let ctx = ModelContext(try makeContainer())
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(food)
        let budget = Budget(monthlyLimit: 300, month: .now, category: food)
        ctx.insert(budget)
        try ctx.save()

        #expect(!budget.isRemovedFromStore)
    }

    /// Deleting a category deletes its budgets; a budget detail left open must see that
    /// without reading a persisted property, which would trap.
    @Test func budgetOfADeletedCategoryIsRemoved() throws {
        let ctx = ModelContext(try makeContainer())
        let food = FinanceTracker.Category(name: "Food", icon: "fork.knife", colorHex: "#FF0000", type: .expense)
        ctx.insert(food)
        let budget = Budget(monthlyLimit: 300, month: .now, category: food)
        ctx.insert(budget)
        try ctx.save()

        try SwiftDataCategoryRepository(context: ctx).delete(food)

        #expect(budget.isRemovedFromStore)
    }
}
