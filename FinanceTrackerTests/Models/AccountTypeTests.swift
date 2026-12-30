import Foundation
import Testing
@testable import FinanceTracker

@Suite("AccountType")
struct AccountTypeTests {
    @Test(arguments: [
        (AccountType.checking, "Checking"),
        (AccountType.savings, "Savings"),
        (AccountType.creditCard, "Credit Card"),
        (AccountType.cash, "Cash"),
        (AccountType.investment, "Investment"),
    ])
    func displayNameMatchesExpected(type: AccountType, expected: String) {
        #expect(type.displayName == expected)
    }

    @Test func creditCardOpeningBalanceIsStoredAsDebt() {
        #expect(AccountType.creditCard.openingBalance(entered: 500) == -500)
        #expect(AccountType.creditCard.openingBalance(entered: 0) == 0)
    }

    @Test(arguments: AccountType.allCases.filter { !$0.isLiability })
    func assetOpeningBalanceIsStoredAsEntered(type: AccountType) {
        #expect(type.openingBalance(entered: 500) == 500)
    }
}
