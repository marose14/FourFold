import Foundation
import Testing

@MainActor
@Suite("Amounts")
struct MoneyTests {
    @Test("Amounts are written with kr, spaces and a comma", arguments: [
        (3_210_250, false, "kr 32 102"), (3_210_250, true, "kr 32 102,50"), (0, false, "kr 0"), (-5_000, true, "-kr 50,00"),
    ])
    func format(minor: Int, decimals: Bool, text: String) {
        // The spaces in the number are ones that never break a line.
        #expect(Money.format(minor, decimals: decimals).replacingOccurrences(of: "\u{00A0}", with: " ") == text)
    }

    @Test("A sign can be shown, and other currencies have their own symbol")
    func signAndSymbol() {
        #expect(Money.format(10_000, showSign: true) == "+ kr 100")
        #expect(Money.format(-10_000, showSign: true) == "- kr 100")
        #expect(Money.format(10_000, currency: "EUR") == "€ 100")
        #expect(Money.format(10_000, currency: "CHF") == "CHF 100")
    }

    @Test("What is typed becomes øre", arguments: [
        ("100", 10_000), ("1 234,50", 123_450), ("1234.5", 123_450), ("-250000", -25_000_000), ("kr 99", 9_900),
        ("0,005", 1),
    ])
    func parse(text: String, minor: Int) {
        #expect(Money.parse(text) == minor)
    }

    @Test("Text that isn't an amount is refused", arguments: ["", "abc", "1,2,3", "12 a", "5 ÷ 0"])
    func parseNonsense(text: String) {
        #expect(Money.parse(text) == nil)
    }

    @Test("Sums: × and ÷ go before + and −", arguments: [
        ("120 + 45,50 × 2", 21_100), ("899 ÷ 4", 22_475), ("10 − 2 − 3", 500), ("2 × 3 + 4 × 5", 2_600),
        ("25 + 12 +", 3_700), ("-20 + 5", -1_500), ("5 × -2", -1_000),
    ])
    func sums(text: String, minor: Int) {
        #expect(Money.parse(text) == minor)
    }

    @Test("An amount shown for editing reads back as the same amount", arguments: [0, 5, 100, 123_450, -99_999, 12_345_678_901])
    func editRoundTrip(minor: Int) {
        #expect(Money.parse(Money.editableString(minor)) == minor)
    }

    @Test("CSV amounts have a dot and two decimals", arguments: [(123_450, "1234.50"), (-5, "-0.05"), (0, "0.00")])
    func csv(minor: Int, text: String) {
        #expect(Money.csvString(minor) == text)
    }

    @Test("Typed currencies become codes", arguments: [("kr", "NOK"), (" nok ", "NOK"), ("", "NOK"), ("€", "EUR"), ("sek", "SEK")])
    func currencyCodes(typed: String, code: String) {
        #expect(Money.code(for: typed) == code)
    }

    @Test("Big numbers get spaces while you type, and lose them again")
    func grouping() {
        let shown = AmountGrouping.grouped("1000 + 2500,5055")
        #expect(shown == "1\u{00A0}000 + 2\u{00A0}500,5055")
        #expect(AmountGrouping.ungrouped(shown) == "1000 + 2500,5055")
    }

    @Test("The calculator's keys")
    func keys() {
        func type(_ keys: [CalculatorKey]) -> String { keys.reduce("") { CalculatorEditing.apply($1, to: $0) } }
        #expect(type([.digit("0"), .digit("5")]) == "5")
        #expect(type([.comma, .digit("5"), .comma]) == "0,5")
        #expect(type([.digit("2"), .op(Calculator.plus), .op(Calculator.times), .digit("3")]) == "2 × 3")
        #expect(type([.op(Calculator.minus), .digit("7")]) == "-7")
        #expect(type([.digit("2"), .op(Calculator.plus), .digit("3"), .equals]) == "5")
    }
}
