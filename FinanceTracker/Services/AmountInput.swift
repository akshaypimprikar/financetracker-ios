import Foundation

/// Parses an amount the user typed, using the locale's decimal separator (the one the decimal pad shows).
nonisolated enum AmountInput {
    /// The whole text or nil, never a valid prefix: `Decimal(string:)` turned "12,50" into 12.
    /// Grouping separators are rejected, because "1,234" and "1.234" mean different amounts in different locales.
    static func decimal(from text: String, locale: Locale = .current) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isNegative = trimmed.hasPrefix("-")
        let number = isNegative ? String(trimmed.dropFirst()) : trimmed

        let parts = number.components(separatedBy: locale.decimalSeparator ?? ".")
        guard parts.count <= 2, parts.contains(where: { !$0.isEmpty }) else { return nil }
        // The decimal pad types the locale's own digits (e.g. Arabic-Indic), so map each to 0-9.
        // `wholeNumberValue` alone also accepts "²" and "①", which aren't decimal digits.
        let digits = parts.map { part in
            part.filter { $0.unicodeScalars.first?.properties.numericType == .decimal }
                .compactMap(\.wholeNumberValue).map(String.init).joined()
        }
        guard zip(parts, digits).allSatisfy({ $0.count == $1.count }) else { return nil }

        let normalized = (digits[0].isEmpty ? "0" : digits[0]) + (digits.count == 2 ? "." + digits[1] : "")
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return isNegative ? -value : value
    }
}
