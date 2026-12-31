import Foundation
import Observation

@Observable
final class BudgetViewModel: ShowsErrors {
    private(set) var budgets: [(Budget, BudgetProgress)] = []
    private(set) var categories: [Category] = []
    var errorMessage: String?
    /// Runs after a delete is saved, so other screens drop the removed budget.
    @ObservationIgnored var onDeleted: (() -> Void)?
    var selectedMonth: Date = {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month], from: .now)) ?? .now
    }()

    var currency: String {
        Locale.current.currency?.identifier ?? "USD"
    }

    private let budgetRepo: any BudgetRepositoryProtocol
    private let transactionRepo: any TransactionRepositoryProtocol
    private let categoryRepo: any CategoryRepositoryProtocol
    private let categorySuggester: any CategorySuggesting
    private let budgetCalcService: BudgetCalculationService

    init(
        budgetRepo: any BudgetRepositoryProtocol,
        transactionRepo: any TransactionRepositoryProtocol,
        categoryRepo: any CategoryRepositoryProtocol,
        categorySuggester: any CategorySuggesting = FoundationModelsCategorySuggester(),
        budgetCalcService: BudgetCalculationService = BudgetCalculationService()
    ) {
        self.budgetRepo = budgetRepo
        self.transactionRepo = transactionRepo
        self.categoryRepo = categoryRepo
        self.categorySuggester = categorySuggester
        self.budgetCalcService = budgetCalcService
    }

    var suggestionsAvailable: Bool { categorySuggester.isAvailable }

    func load() throws {
        // Fetches are held in locals and published state is only written after every
        // fetch below has succeeded — a mid-load throw (e.g. budgetRepo/transactionRepo
        // fetch failing after categoryRepo's already returned) must never leave
        // `categories` updated while `budgets`/`unbudgetedCategories` (derived from it)
        // stay stale, which is exactly the inconsistency the old field-by-field
        // assignment order could produce.
        let fetchedCategories = try categoryRepo.fetchAll()
        let cal = Calendar.current
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: selectedMonth)),
              let end = cal.date(byAdding: .month, value: 1, to: start) else {
            categories = fetchedCategories
            return
        }
        let allBudgets = try budgetRepo.fetchAll(for: selectedMonth)
        let allTx = try transactionRepo.fetchAll()

        let computedBudgets = allBudgets.map { budget in
            let txs = allTx.filter {
                $0.category?.id == budget.category.id &&
                $0.date >= start && $0.date < end
            }
            return (budget, budgetCalcService.progress(budget: budget, transactions: txs))
        }
        let budgetedIDs = Set(computedBudgets.map { $0.0.category.id })

        categories = fetchedCategories
        budgets = computedBudgets
        unbudgetedCategories = fetchedCategories.filter { !budgetedIDs.contains($0.id) }
    }

    enum BudgetError: Error {
        case duplicateBudget
    }

    func add(category: Category, monthlyLimit: Decimal) throws {
        let cal = Calendar.current
        guard let month = cal.date(from: cal.dateComponents([.year, .month], from: selectedMonth)) else { return }
        if let _ = try budgetRepo.fetch(for: category, in: month) {
            throw BudgetError.duplicateBudget
        }
        let budget = Budget(monthlyLimit: monthlyLimit, month: month, category: category)
        try budgetRepo.save(budget)
        refreshAfterSave { try load() }
    }

    func deleteRequest(for budget: Budget) -> DeleteRequest {
        DeleteRequest(
            title: "Delete the \(budget.category.name) budget?",
            message: "Your transactions stay as they are.",
            perform: { [self] in attempt("Couldn't delete the budget.") { try delete(budget) } }
        )
    }

    func delete(_ budget: Budget) throws {
        try budgetRepo.delete(budget)
        // The delete is saved: the Dashboard must reload even if this screen's re-fetch throws.
        defer { onDeleted?() }
        if !refreshAfterSave({ try load() }) {
            budgets.removeAll { $0.0 === budget }
        }
    }

    private(set) var unbudgetedCategories: [Category] = []

    static let defaultSpendingHistoryMonths = 12
    var spendingHistoryMonths: Int = BudgetViewModel.defaultSpendingHistoryMonths

    func monthlySpendingHistory(for category: Category) -> [MonthlySpendingPoint] {
        let cal = Calendar.current
        let base = cal.date(from: cal.dateComponents([.year, .month], from: selectedMonth)) ?? selectedMonth
        return (0..<spendingHistoryMonths).reversed().compactMap { offset -> MonthlySpendingPoint? in
            guard let month = cal.date(byAdding: .month, value: -offset, to: base) else { return nil }
            let txs = (try? transactionRepo.fetch(for: category, in: month)) ?? []
            let total = budgetCalcService.totalSpent(transactions: txs)
            return MonthlySpendingPoint(month: month, spent: total)
        }
    }
}
