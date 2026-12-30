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
    func testCreditCardAmountOwedShowsAsNegativeBalance() {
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
        XCTAssertTrue(app.staticTexts["-$500.00"].firstMatch.waitForExistence(timeout: timeout))
    }

    func testEmptyStateShowsWhenNoAccountsExist() {
        app.tabBars.firstMatch.buttons["Accounts"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["No Accounts Yet"].waitForExistence(timeout: timeout))
    }
}
