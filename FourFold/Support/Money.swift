import Foundation

/// Formatting and parsing of amounts stored in minor units (øre).
enum Money {
    private static func formatter(decimals: Bool) -> NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "\u{00A0}"   // non-breaking space: "32 102"
        f.decimalSeparator = ","
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = decimals ? 2 : 0
        f.maximumFractionDigits = decimals ? 2 : 0
        return f
    }

    private static let wholeFormatter = formatter(decimals: false)
    private static let decimalFormatter = formatter(decimals: true)

    /// What was typed as an account's currency, as its code: "kr" and "" are "NOK", "€" is "EUR".
    static func code(for typed: String) -> String {
        let code = typed.trimmingCharacters(in: .whitespaces).uppercased()
        switch code {
        case "", "KR", "KR.", "NKR", "KRONER": return "NOK"
        case "€", "EURO": return "EUR"
        case "$": return "USD"
        case "£": return "GBP"
        default: return code
        }
    }

    static func symbol(for currencyCode: String) -> String {
        switch code(for: currencyCode) {
        case "NOK", "SEK", "DKK": return "kr"
        case "EUR": return "€"
        case "USD": return "$"
        case "GBP": return "£"
        default: return currencyCode.uppercased()
        }
    }

    /// "kr 32 102" or "kr 32 102,50"
    static func format(_ minor: Int,
                       currency: String = "NOK",
                       decimals: Bool = false,
                       showSign: Bool = false) -> String {
        let value = NSDecimalNumber(decimal: Decimal(abs(minor)) / 100)
        let f = decimals ? decimalFormatter : wholeFormatter
        let number = f.string(from: value) ?? "0"
        let sign: String
        if showSign {
            sign = minor < 0 ? "- " : "+ "
        } else {
            sign = minor < 0 ? "-" : ""
        }
        return "\(sign)\(symbol(for: currency)) \(number)"
    }

    /// Plain number without currency, for chart axes: "60 000"
    static func plain(_ wholeUnits: Double) -> String {
        wholeFormatter.string(from: NSNumber(value: wholeUnits)) ?? "\(Int(wholeUnits))"
    }

    /// Text shown in an amount field when editing: "1234,50"
    static func editableString(_ minor: Int) -> String {
        let value = Decimal(minor) / 100
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.decimalSeparator = ","
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f.string(from: NSDecimalNumber(decimal: value)) ?? ""
    }

    /// Parses "1 234,50", "1234.5", "-250000" into minor units. A sum from the calculator
    /// works too: "120 + 45,50 × 2" → 21100 (see `Calculator.evaluate`).
    static func parse(_ text: String) -> Int? {
        guard let decimal = Calculator.evaluate(text) else { return nil }
        var scaled = decimal * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    /// `total` divided in the same proportions as `parts`. The øre left over by rounding go to the largest ones,
    /// so it always adds up. When it is what the parts come to, they stay as they are.
    static func divide(_ total: Int, like parts: [Int]) -> [Int] {
        let sum = parts.reduce(0, +)
        guard sum != 0, sum != total else { return parts }
        var result = parts.map { Int((Double(total) * Double($0) / Double(sum)).rounded(.towardZero)) }
        var rest = total - result.reduce(0, +)
        let largestFirst = parts.indices.sorted { (abs(parts[$0]), $1) > (abs(parts[$1]), $0) }
        var next = 0
        while rest != 0 {
            result[largestFirst[next % largestFirst.count]] += rest.signum()
            rest -= rest.signum()
            next += 1
        }
        return result
    }

    /// Minor units as a machine-readable decimal string for CSV: "1234.50"
    static func csvString(_ minor: Int) -> String {
        let sign = minor < 0 ? "-" : ""
        let a = abs(minor)
        let cents = a % 100
        let centsText = cents < 10 ? "0\(cents)" : "\(cents)"
        return "\(sign)\(a / 100).\(centsText)"
    }
}
