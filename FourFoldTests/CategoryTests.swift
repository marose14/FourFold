import Foundation
import Testing

@MainActor
@Suite("Categories and divided expenses")
struct CategoryTests {
    let book = TestBook()

    @Test("The title of a divided expense", arguments: [
        (1, "Food"), (2, "Food & Home"), (3, "Food, Home & Fun"), (4, "Food +3"),
    ])
    func title(count: Int, title: String) {
        let all = ["Food", "Home", "Fun", "Travel"].map { book.category($0) }
        let t = book.expense(100, day(2026, 1, 1))
        t.setCategoryParts(all.prefix(count).map { ($0, 10_000 / count) }, in: book.context)
        #expect(t.categoryTitle == title)
        // A bill with the same categories is called the same.
        let bill = book.bill(100, from: day(2026, 1, 1))
        bill.parts = all.prefix(count).map { RecurringBill.Part(categoryID: $0.id, amountMinor: 0) }
        #expect(bill.categoryTitle(in: all) == title)
    }

    @Test("Without a category")
    func uncategorized() {
        #expect(book.expense(100, day(2026, 1, 1)).categoryTitle == "Uncategorized")
        #expect(book.bill(100, from: day(2026, 1, 1)).categoryTitle(in: []) == "Uncategorized")
    }

    @Test("Lists of categories: sub-categories right after their own, and archived ones only when in use")
    func grouped() {
        let food = book.category("Food"), home = book.category("Home"), old = book.category("Old", isArchived: true)
        let snacks = book.category("Snacks", in: food), used = book.category("Used", in: food, isArchived: true)
        let salary = book.category("Salary", kind: .income)
        let all = [snacks, home, old, salary, food, used]     // in any order
        #expect(all.grouped(.expense).map(\.name) == ["Home", "Food", "Snacks"])
        #expect(all.grouped(.expense, withArchived: [used.id]).map(\.name) == ["Home", "Food", "Snacks", "Used"])
        #expect(all.grouped(.income).map(\.name) == ["Salary"])
        #expect([food, snacks].map(\.indentedName) == ["Food", "    Snacks"])
    }

    @Test("A description is shown by its first line", arguments: [("Netflix\nfamily", "Netflix"), ("\nCinema", "Cinema"), ("", "")])
    func firstLine(note: String, shown: String) {
        #expect(note.firstLine == shown)
    }

    @Test("Dividing in one category is the same as choosing it")
    func onePart() throws {
        let food = book.category("Food"), home = book.category("Home")
        let t = book.expense(100, day(2026, 1, 1))
        t.setCategoryParts([(food, 4_000), (home, 6_000)], in: book.context)
        #expect(t.isSplit)
        #expect(t.category == nil)
        t.setCategoryParts([(food, 10_000), (home, 0)], in: book.context)
        try book.context.save()
        #expect(!t.isSplit)
        #expect(t.category?.name == "Food")
    }

    @Test("Dividing: too little, too much and just right")
    func status() {
        let food = book.category("Food"), home = book.category("Home")
        func split(_ total: String, _ a: String, _ b: String, moneyBack: Bool = false) -> SplitAmounts {
            SplitAmounts(categories: [food, home], totalText: total, partTexts: [food.id: a, home.id: b], allowsNegative: moneyBack)
        }
        #expect(split("", "", "").status == .empty)
        #expect(split("100", "60", "").status == .left(4_000))
        #expect(split("100", "60", "50").status == .tooMuch(1_000))
        #expect(split("100", "100", "").status == .missing("Home"))
        #expect(split("100", "60", "abc").status == .notANumber("Home"))
        #expect(split("100", "25 + 35", "40").status == .done(10_000))
        // Without a total, the parts make it.
        #expect(split("", "60", "50").status == .done(11_000))
        #expect(split("-100", "-60", "-40", moneyBack: true).status == .done(-10_000))
        #expect(split("-100", "-60", "", moneyBack: true).status == .left(4_000))
        #expect(split("-100", "-60", "-50", moneyBack: true).status == .tooMuch(1_000))
    }
}
