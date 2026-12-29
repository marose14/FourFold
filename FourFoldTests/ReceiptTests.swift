import Foundation
import Testing

@MainActor
@Suite("Reading receipts")
struct ReceiptTests {
    let now = day(2026, 12, 26)

    @Test("A receipt from a grocery shop")
    func groceries() {
        let info = ReceiptParser.parse(lines: [
            "REMA 1000", "Storgata 1, Oslo", "Org.nr 123 456 789", "Dato: 23.12.2026  14:05",
            "MELK LETT 1L  15%  22,90", "BRØD GROVT  38,50", "BANAN", "0,812 kg x 24,90  20,22",
            "PANT  2,00", "RABATT  -5,00", "TOTAL NOK  78,62", "BANKAXEPT  78,62",
        ], now: now)
        #expect(info.merchant == "Rema 1000")
        #expect(info.totalMinor == 7_862)
        #expect(info.date.map(Bills.key) == "2026-12-23")
        #expect(info.foreignCurrency == nil)
        // The deposit is added to the item above it, and the discount taken off it.
        #expect(info.items == [ReceiptItem(name: "MELK LETT 1L", amountMinor: 2_290),
                               ReceiptItem(name: "BRØD GROVT", amountMinor: 3_850),
                               ReceiptItem(name: "BANAN", amountMinor: 1_722)])
    }

    @Test("Dates are found in many forms", arguments: [
        "23.12.2026 14:05", "Dato 23.12.26", "2026-12-23", "23. desember 2026", "Dec 23, 2026", "12/23/2026",
    ])
    func dates(line: String) {
        #expect(ReceiptParser.date(in: [line], now: now).map(Bills.key) == "2026-12-23")
    }

    @Test("Not the date you can return it by, and not one that hasn't been", arguments: ["Byttefrist 20.12.2026", "31.12.2026", "31.02.2026"])
    func otherDates(line: String) {
        #expect(ReceiptParser.date(in: [line], now: now) == nil)
    }

    @Test("Foreign receipts", arguments: [("TOTAL € 12,50", "EUR"), ("TOTAL 12.50 USD", "USD"), ("Summa 100,00 SEK", "SEK")])
    func foreign(line: String, currency: String) {
        #expect(ReceiptParser.foreignCurrency(in: [line]) == currency)
        #expect(ReceiptParser.foreignCurrency(in: [line, "Beløp NOK 140,00"]) == nil)
    }

    @Test("Nothing to find")
    func nothing() {
        #expect(ReceiptParser.parse(lines: [], now: now).foundNothing)
    }

    @Test("Items: the total follows, or the difference is shown")
    func items() {
        let book = TestBook()
        let food = book.category("Food"), home = book.category("Home")
        var items = [PlacedItem(name: "Milk", amountMinor: 2_000, category: food), PlacedItem(name: "Soap", amountMinor: 3_000, category: home)]
        items.edit { $0[0].amountMinor = 2_500 }
        #expect(items.totalMinor == 5_500)
        items.setTotal(6_000)
        #expect(items.totalMinor == 6_000)
        #expect(items.last?.isDifference == true)
        #expect(items.last?.category?.name == "Home")   // the largest one
        // Now the total from the receipt stays.
        items.edit { $0.removeAll { $0.name == "Milk" } }
        #expect(items.totalMinor == 6_000)
        items.keep(in: [food])
        #expect(items.parts.map(\.category.name) == ["Food"])
    }

    /// Whether the summary could be saved with these items: the parts and what you get back make the total.
    private func addsUp(_ items: [PlacedItem]) -> Bool {
        SplitAmounts(categories: items.categories, totalText: Money.editableString(items.totalMinor),
                     partTexts: Dictionary(uniqueKeysWithValues: items.parts.map { ($0.category.id, Money.editableString($0.amountMinor)) }),
                     owed: ("Owed to me", Money.editableString(items.owedMinor))).isReady
    }

    @Test("Items you get back are in their own account, not in a category")
    func owedItems() {
        let book = TestBook()
        let food = book.category("Food"), home = book.category("Home"), owed = book.account("Owed to me", type: .other)
        var items = [PlacedItem(name: "Milk", amountMinor: 2_000, category: food),
                     PlacedItem(name: "Soap", amountMinor: 3_000, category: home),
                     PlacedItem(name: "Cake", amountMinor: 5_000)]
        items.move([items[1], items[2]], to: .owed(owed))
        #expect(items.unsorted.isEmpty)
        #expect(items.owedMinor == 8_000)
        #expect(items.categories.map(\.name) == ["Food"])
        #expect(addsUp(items))

        // All of it: the expense is still in the category most of it was in.
        items.move([items[0]], to: .owed(owed))
        #expect(items.owedMinor == 10_000)
        #expect(items.parts.isEmpty)
        #expect(items.categories.map(\.name) == ["Home"])
        items.setTotal(11_000)
        #expect(items.owedMinor == 11_000)

        // Moved back, and the others forgotten: the cake never had a category.
        items.setTotal(10_000)
        items.move([items[0]], to: .category(home))
        #expect(items.owedMinor == 8_000)
        #expect(items.parts.map(\.amountMinor) == [2_000])
        items.forgetOwed()
        #expect(items.unsorted.map(\.name) == ["Cake"])
        #expect(!items.hasOwed)
    }

    @Test("Items you get back always add up with the rest, also with a discount")
    func owedDiscounts() {
        let book = TestBook()
        let food = book.category("Food"), home = book.category("Home")
        // The discount is on your side: you can't get back more than you paid.
        var items = [PlacedItem(name: "Cake", amountMinor: 10_000, category: home, isOwed: true),
                     PlacedItem(name: "Discount", amountMinor: -2_000, category: food)]
        #expect(items.owedMinor == 8_000)
        #expect(items.parts.map(\.amountMinor) == [0])
        #expect(addsUp(items))
        // Only the discount is on the other side: that is nothing to get back.
        items = [PlacedItem(name: "Milk", amountMinor: 3_000, category: food), PlacedItem(name: "Soap", amountMinor: 6_000, category: home),
                 PlacedItem(name: "Discount", amountMinor: -1_000, category: food, isOwed: true)]
        #expect(items.owedMinor == 0)
        #expect(items.parts.map(\.amountMinor) == [5_000, 3_000])
        #expect(addsUp(items))
    }

    @Test("Items you get back stay that way when you pick other categories, and aren't remembered")
    func owedAndCategories() {
        let book = TestBook()
        let food = book.category("Food"), home = book.category("Home"), fun = book.category("Fun")
        var items = [PlacedItem(name: "Milk", amountMinor: 2_000, category: food),
                     PlacedItem(name: "Testsåpe owed", amountMinor: 3_000, category: home, isMoved: true, isOwed: true)]
        Preferences.rememberMovedItems(items)
        #expect(Preferences.categoryID(forItem: "Testsåpe owed") == nil)
        items.keep(in: [fun])
        #expect(items.parts.map(\.category.name) == ["Fun"])
        #expect(items.owedMinor == 3_000)
        items.keep(in: [food, home])
        #expect(items.unsorted.map(\.name) == ["Milk"])   // only what you pay yourself has to be sorted
        #expect(items.owedMinor == 3_000)
    }
}
