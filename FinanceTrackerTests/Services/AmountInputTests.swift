import Foundation
import Testing
@testable import FinanceTracker

@Suite("AmountInput")
struct AmountInputTests {
    private let us = Locale(identifier: "en_US")
    private let germany = Locale(identifier: "de_DE")

    private func amount(_ string: String) -> Decimal? {
        Decimal(string: string, locale: Locale(identifier: "en_US_POSIX"))
    }

    @Test func decimalCommaIsNotTruncated() {
        #expect(AmountInput.decimal(from: "12,50", locale: germany) == amount("12.5"))
    }

    @Test func decimalPointParses() {
        #expect(AmountInput.decimal(from: "12.50", locale: us) == amount("12.5"))
    }

    @Test(arguments: ["12", " 12 ", "12.", "12.0"])
    func wholeAmountsParse(text: String) {
        #expect(AmountInput.decimal(from: text, locale: us) == 12)
    }

    @Test func leadingSeparatorAndMinusParse() {
        #expect(AmountInput.decimal(from: ".5", locale: us) == amount("0.5"))
        #expect(AmountInput.decimal(from: "-12.50", locale: us) == amount("-12.5"))
    }

    /// The decimal pad types the locale's own digits.
    @Test func arabicIndicDigitsParse() {
        let text = "\u{0661}\u{0662}\u{066B}\u{0665}"
        #expect(AmountInput.decimal(from: text, locale: Locale(identifier: "ar_EG")) == amount("12.5"))
    }

    /// Anything not understood in full is rejected, never cut to a valid prefix.
    @Test(arguments: ["", " ", ".", "-", "12,50", "1,234.56", "1.2.3", "12abc", "abc", "1 2", "--5",
                     "5\u{00B2}", "1\u{2460}", "\u{4E94}"])
    func textThatDoesNotFullyParseIsRejected(text: String) {
        #expect(AmountInput.decimal(from: text, locale: us) == nil)
    }
}
