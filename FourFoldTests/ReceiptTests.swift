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

    private func items(_ lines: [String]) -> [ReceiptItem] { ReceiptParser.parse(lines: lines, now: now).items }

    @Test("A receipt from Trumf: the total at the top, long names on two lines and all deposits together")
    func trumf() {
        let info = ReceiptParser.parse(lines: [
            "KIWI Storgata", "03. des. 2026 kl. 12:10", "Kjøpesum  110,00 kr", "Grunnbonus + 1%  +1,10 kr",
            "KIWI PLUSS Frukt & Grønt + 14%  +2,80 kr", "Total Trumf-bonus  3,90 kr", "Varer",
            "Havregryn lettkokte  30,00 kr", "1kg møllerens", "1 stk  1 %", "Epler røde  20,00 kr", "412 gram  15 %",
            "Tast pant utgående salg av emb  6,00 kr", "2 stk  0 %", "Brus 1,5l  54,00 kr", "2 stk  1 %",
            "Bonusgrunnlag  MVA%  MVA-kr  Sum", "3,39 kr  15 %  0,51 kr  3,90 kr", "3,39 kr  0,51 kr  3,90 kr",
        ], now: now)
        #expect(info.merchant == "Kiwi")
        #expect(info.totalMinor == 11_000)
        #expect(info.items == [ReceiptItem(name: "Havregryn lettkokte 1kg møllerens", amountMinor: 3_000),
                               ReceiptItem(name: "Epler røde", amountMinor: 2_000),
                               ReceiptItem(name: "Pant", amountMinor: 600),
                               ReceiptItem(name: "Brus 1,5l", amountMinor: 5_400)])
    }

    @Test("A receipt from Coop: offers, returned bottles, and signs that aren't euros")
    func coop() {
        let info = ReceiptParser.parse(lines: [
            "€SÅPE 500ML  30.00", "BRUS 1.5L  25.00", "PANT  3.00", "TRUSE PANT STR  40.00", "Rabatt: NOK 40.00 (50% av 80.00)",
            "Sjokolade 3 for", "SJOKOLADE 200G  (100.00)", "Antall: 2 stk 50.00 kr/stk", "SJOKOLADE 200G  (50.00)",
            "Sum  (150.00)", "Mixrabatt  (- 60.00)", "Sum mix  90.00", "PANTELAPP  - 20.00",
            "Totalt (6 Artikler)  168.00", "Bank:  168.00", "Herav", "Dagligvarer  188.00",
        ], now: now)
        #expect(info.merchant == nil)
        #expect(info.foreignCurrency == nil)
        #expect(info.addsUp)
        #expect(info.items == [ReceiptItem(name: "SÅPE 500ML", amountMinor: 3_000),
                               ReceiptItem(name: "BRUS 1.5L", amountMinor: 2_800),
                               ReceiptItem(name: "TRUSE PANT STR", amountMinor: 4_000),
                               ReceiptItem(name: "SJOKOLADE 200G", amountMinor: 9_000),
                               ReceiptItem(name: "PANTELAPP", amountMinor: -2_000)])
    }

    @Test("Prices written in other ways", arguments: ["OST  39,-", "OST  39 kr", "OST  39,00 F", "OST  39", "OST  39 00"])
    func otherPrices(line: String) {
        #expect(items(["MELK  21,00", line, "TOTAL  60,00"]) == [ReceiptItem(name: "MELK", amountMinor: 2_100),
                                                                 ReceiptItem(name: "OST", amountMinor: 3_900)])
    }

    @Test("Lines that could be an item only count when the total needs them")
    func unsureLines() {
        #expect(items(["MELK  21,00", "Bord  12", "TOTAL  21,00"]).map(\.name) == ["MELK"])
        #expect(items(["MELK  21,00", "Bord  12", "BOLLE  39", "TOTAL  60,00"]).map(\.name) == ["MELK", "BOLLE"])
        #expect(items(["MELK  21,00", "BONUS KAFFE  39,00", "TOTAL  60,00"]).map(\.name) == ["MELK", "BONUS KAFFE"])
        #expect(items(["MELK  21,00", "39,00", "BRØD", "TOTAL  60,00"]).map(\.name) == ["MELK", "BRØD"])
        // Two that fit: no way to know which.
        #expect(items(["MELK  21,00", "Bord  39", "BOLLE  39", "TOTAL  60,00"]).map(\.name) == ["MELK"])
    }

    @Test("A sum halfway doesn't end the list, but the real total does")
    func sumHalfway() {
        let info = ReceiptParser.parse(lines: ["MELK  21,00", "SUM  21,00", "OST  39,00", "TOTAL  60,00", "BANKAXEPT  60,00"], now: now)
        #expect(info.totalMinor == 6_000)
        #expect(info.items.map(\.name) == ["MELK", "OST"])
        let paid = ReceiptParser.parse(lines: ["MELK  21,00", "TOTAL  21,00", "Kontant  50,00", "Tilbake  -29,00"], now: now)
        #expect(paid.totalMinor == 2_100)
        #expect(paid.items.map(\.name) == ["MELK"])
    }

    @Test("Large letters across the lines are left out, a large shop name isn't")
    func watermark() {
        func word(_ text: String, _ left: Double, _ middle: Double, height: Double = 0.01) -> ReceiptReader.Word {
            ReceiptReader.Word(text: text, left: CGPoint(x: left, y: middle), right: CGPoint(x: left + 0.1, y: middle),
                               height: height, middle: middle)
        }
        let words = [word("SHOP", 0.4, 0.95, height: 0.03), word("MELK", 0, 0.80), word("21.00", 0.9, 0.80),
                     word("OST", 0, 0.785), word("39.00", 0.9, 0.785), word("KVITTERING", 0.3, 0.79, height: 0.08),
                     word("BOLLE", 0, 0.77), word("12.00", 0.9, 0.77), word("TOTALT", 0, 0.75, height: 0.018),
                     word("72.00", 0.9, 0.75, height: 0.018)]
        #expect(ReceiptReader.rows(ReceiptReader.withoutWatermark(words))
                == ["SHOP", "MELK  21.00", "OST  39.00", "BOLLE  12.00", "TOTALT  72.00"])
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
