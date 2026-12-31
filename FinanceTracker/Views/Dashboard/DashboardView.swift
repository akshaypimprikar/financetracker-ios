import SwiftUI
import Charts

struct DashboardView: View {
    @Bindable var viewModel: DashboardViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.cardPadding) {
                netWorthCard
                spendingCard

                if !viewModel.categorySpending.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.contentSpacing) {
                        Text("Spending by Category").font(Theme.Typography.sectionHeader)
                        Chart(viewModel.categorySpending) { item in
                            BarMark(
                                x: .value("Category", item.category.name),
                                y: .value("Spent", NSDecimalNumber(decimal: item.amount).doubleValue)
                            )
                            .foregroundStyle(Theme.Charts.spendingBar)
                        }
                        .frame(minHeight: Theme.Charts.minHeight)
                        .padding(.horizontal, Theme.Spacing.cardPadding)
                    }
                }

                if !viewModel.budgetProgresses.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.contentSpacing) {
                        Text("Budgets").font(Theme.Typography.sectionHeader)
                        ForEach(viewModel.budgetProgresses, id: \.0.id) { budget, progress in
                            BudgetProgressCard(budget: budget, progress: progress,
                                               currency: viewModel.currency)
                        }
                    }
                }

                if !viewModel.recentTransactions.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.contentSpacing) {
                        Text("Recent Transactions").font(Theme.Typography.sectionHeader)
                        ForEach(viewModel.recentTransactions) { tx in
                            TransactionRow(transaction: tx)
                                .padding(.vertical, Theme.Spacing.tight)
                        }
                    }
                }
            }
            .padding(Theme.Spacing.cardPadding)
        }
        .navigationTitle("Dashboard")
        .onAppear {
            viewModel.attempt("Couldn't load the dashboard.") { try viewModel.load() }
        }
        .errorAlert($viewModel.errorMessage)
    }

    private var netWorthCard: some View {
        VStack(spacing: Theme.Spacing.compact) {
            Text("Net Worth")
                .font(Theme.Typography.rowSubtitle)
                .foregroundStyle(.secondary)
            Text(viewModel.netWorth, format: .currency(code: viewModel.currency))
                .font(Theme.Typography.amountDisplay)
                .foregroundStyle(viewModel.netWorth >= 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.Colors.destructive))
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.cardPadding)
        .glassCardBackground(cornerRadius: Theme.Spacing.cornerRadiusCardLarge, tint: Theme.Glass.netWorthTint)
    }

    private var spendingCard: some View {
        HStack {
            Text("Spent this month")
            Spacer()
            Text(viewModel.spendingThisMonth, format: .currency(code: viewModel.currency))
                .bold()
        }
        .padding(Theme.Spacing.cardPadding)
        .glassCardBackground(cornerRadius: Theme.Spacing.cornerRadiusCard, tint: Theme.Glass.spendingTint)
    }
}

private extension View {
    func glassCardBackground(cornerRadius: CGFloat, tint: LinearGradient) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return self
            .background(shape.fill(Theme.Glass.cardMaterial).overlay(shape.fill(tint)))
            .shadow(color: Theme.Glass.cardShadowColor, radius: Theme.Glass.cardShadowRadius, y: Theme.Glass.cardShadowY)
    }
}

private struct BudgetProgressCard: View {
    let budget: Budget
    let progress: BudgetProgress
    let currency: String

    var body: some View {
        // A card SwiftUI keeps alive can redraw after a category delete takes its budget.
        if !budget.isRemovedFromStore {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.compact) {
            HStack {
                Text(budget.category.name)
                    .font(.subheadline)
                Spacer()
                Text(progress.spent, format: .currency(code: currency))
                    .font(.subheadline.bold())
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
