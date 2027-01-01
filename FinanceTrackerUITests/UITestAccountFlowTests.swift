import XCTest

final class UITestAccountFlowTests: UITestBase {

    func testAddAccountAppearsInList() {
        app.tabBars.firstMatch.buttons["Accounts"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: timeout))
        app.buttons["add-account-button"].tap()

        let nameField = app.textFields["account-name-field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: timeout))
        nameField.tap()
        nameField.typeText("Test Checking")
        tapWhenEnabled(app.buttons["add-account-confirm"])

        XCTAssertTrue(app.staticTexts["Test Checking"].waitForExistence(timeout: timeout))
    }

    /// The decimal pad has no minus key, so an amount owed is typed as a positive number.
    func testCreditCardAmountOwedLowersNetWorth() {
        app.tabBars.firstMatch.buttons["Accounts"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: timeout))
        app.buttons["add-account-button"].tap()

        let nameField = app.textFields["account-name-field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: timeout))
        nameField.tap()
        nameField.typeText("Test Card")
        app.buttons["account-type-picker"].tap()
        let creditCard = app.buttons["Credit Card"]
        XCTAssertTrue(creditCard.waitForExistence(timeout: timeout))
        creditCard.tap()
        XCTAssertTrue(app.staticTexts["Amount Owed"].waitForExistence(timeout: timeout))

        let balanceField = app.textFields["account-opening-balance-field"]
        balanceField.tap()
        balanceField.typeText("500")
        tapWhenEnabled(app.buttons["add-account-confirm"])

        XCTAssertTrue(app.staticTexts["Test Card"].waitForExistence(timeout: timeout))
        XCTAssertEqual(app.staticTexts["accounts-net-worth"].label, "-$500.00")
    }

    /// Deleting an account also deletes its transactions. The Dashboard and Transactions tabs
    /// stay loaded, so they must drop those transactions before they are drawn again.
    func testDeletingAccountWithATransactionDoesNotCrash() {
        addMyBankWithCoffeeShop()
        app.tabBars.firstMatch.buttons["Dashboard"].tap()
        XCTAssertTrue(app.staticTexts["Coffee Shop"].waitForExistence(timeout: timeout))

        app.tabBars.firstMatch.buttons["Accounts"].tap()
        deleteMyBank()

        app.tabBars.firstMatch.buttons["Transactions"].tap()
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: timeout))
        app.tabBars.firstMatch.buttons["Dashboard"].tap()
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.staticTexts["Coffee Shop"].exists)
    }

    /// An open transaction detail must not read its transaction once its account is deleted.
    func testDetailOfATransactionWhoseAccountWasDeletedShowsDeleted() {
        addMyBankWithCoffeeShop()
        let row = app.staticTexts["Coffee Shop"]
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        row.tap()
        XCTAssertTrue(app.navigationBars["Transaction"].waitForExistence(timeout: timeout))

        app.tabBars.firstMatch.buttons["Accounts"].tap()
        deleteMyBank()

        app.tabBars.firstMatch.buttons["Transactions"].tap()
        XCTAssertTrue(app.staticTexts["Transaction Deleted"].waitForExistence(timeout: timeout))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: timeout))
    }

    /// Delete asks first and names the transactions that go with the account; Cancel keeps it.
    func testAccountDeleteAsksFirstAndCancelKeepsIt() {
        addMyBankWithCoffeeShop()
        app.tabBars.firstMatch.buttons["Accounts"].tap()
        let row = app.staticTexts["My Bank"]
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        row.swipeLeft()
        app.buttons["Delete"].tap()

        let alert = app.alerts["Delete “My Bank”?"]
        XCTAssertTrue(alert.waitForExistence(timeout: timeout))
        XCTAssertTrue(alert.staticTexts["Its 1 transaction will be deleted too. This can't be undone."].exists)
        alert.buttons["Cancel"].tap()

        XCTAssertTrue(alert.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["My Bank"].exists)
    }

    func testEmptyStateShowsWhenNoAccountsExist() {
        app.tabBars.firstMatch.buttons["Accounts"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["No Accounts Yet"].waitForExistence(timeout: timeout))
    }

    /// Adds the account "My Bank" and a "Coffee Shop" transaction in it; ends on the Transactions tab.
    private func addMyBankWithCoffeeShop() {
        app.tabBars.firstMatch.buttons["Accounts"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: timeout))
        app.buttons["add-account-button"].tap()
        let nameField = app.textFields["account-name-field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: timeout))
        nameField.tap()
        nameField.typeText("My Bank")
        tapWhenEnabled(app.buttons["add-account-confirm"])
        XCTAssertTrue(app.staticTexts["My Bank"].waitForExistence(timeout: timeout))

        app.tabBars.firstMatch.buttons["Transactions"].tap()
        app.buttons["add-transaction-button"].tap()
        let payeeField = app.textFields["transaction-payee-field"]
        XCTAssertTrue(payeeField.waitForExistence(timeout: timeout))
        payeeField.tap()
        payeeField.typeText("Coffee Shop")
        let amountField = app.textFields["transaction-amount-field"]
        amountField.tap()
        amountField.typeText("12.50")
        tapWhenEnabled(app.buttons["add-transaction-confirm"])
        XCTAssertTrue(app.staticTexts["Coffee Shop"].waitForExistence(timeout: timeout))
    }

    /// Swipe-deletes "My Bank" on the Accounts tab, its only account.
    private func deleteMyBank() {
        let row = app.staticTexts["My Bank"]
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        row.swipeLeft()
        app.buttons["Delete"].tap()
        // iOS 26 reports an alert button nested in a button with the same identifier.
        let confirm = app.alerts.buttons["confirm-delete-button"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["No Accounts Yet"].waitForExistence(timeout: timeout))
    }
}
