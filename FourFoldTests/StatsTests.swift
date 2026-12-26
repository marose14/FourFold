import Foundation
import Testing

@MainActor
@Suite("Income, expenses and budgets")
struct StatsTests {
    let book = TestBook()

    @Test("Transfers are neither income nor expenses, and money back lowers what was spent")
    func totals() throws {
        let main = book.account("Main"), savings = book.account("Savings")
        book.income(1_000, day(2026, 5, 1), to: main)
        book.expense(300, day(2026, 5, 2), from: main)
        book.expense(-100, day(2026, 5, 3), from: main)
        book.transfer(500, day(2026, 5, 4), from: main, to: savings)
        book.expense(77, day(2026, 6, 1), from: main)
        let may = Stats.totals(try book.transactions(), in: month(2026, 5))
        #expect(may.income == 100_000)
        #expect(may.expenses == 20_000)
    }

    @Test("Without giving: the share set aside and the gifts are left out")
    func withoutGiving() throws {
        let charity = book.category("Charity", isGiving: true)
        book.income(1_000, day(2026, 5, 1), give: 10)
        book.expense(300, day(2026, 5, 2))
        book.expense(50, day(2026, 5, 3), charity)
        let may = Stats.totals(try book.transactions(), in: month(2026, 5), includeGiving: false)
        #expect(may.income == 90_000)
        #expect(may.expenses == 30_000)
    }

    @Test("The first moment of a month belongs to it, and the first of the next doesn't")
    func monthEdges() throws {
        let may = month(2026, 5)
        book.expense(1, may.start)
        book.expense(2, may.end)
        book.expense(4, may.end.addingTimeInterval(-1))
        let all = try book.transactions()
        #expect(Stats.totals(all, in: may).expenses == 500)
        #expect(Stats.within(all, may).map(\.amountMinor) == [100, 400])
    }

    @Test("The last months, oldest first, also across New Year")
    func lastMonths() throws {
        book.expense(10, day(2025, 12, 31))
        book.expense(20, day(2026, 1, 1))
        let points = Stats.lastMonths(3, sorted: try book.transactions(), now: day(2026, 1, 15))
        #expect(points.map(\.expenses) == [0, 1_000, 2_000])
        #expect(Stats.months(ofYear: 2026, sorted: try book.transactions(), now: day(2026, 3, 1)).count == 3)
    }

    @Test("The pie: by main category, largest first, with a divided expense in each of its categories")
    func byCategory() throws {
        let food = book.category("Food"), snacks = book.category("Snacks", in: food), home = book.category("Home")
        book.expense(100, day(2026, 5, 1), snacks)
        let divided = book.expense(90, day(2026, 5, 2))
        divided.setCategoryParts([(food, 3_000), (home, 6_000)], in: book.context)
        book.expense(10, day(2026, 5, 3))
        let all = try book.transactions()
        let slices = Stats.expensesByCategory(all, in: month(2026, 5))
        #expect(slices.map(\.name) == ["Food", "Home", "Uncategorized"])
        #expect(slices.map(\.amountMinor) == [13_000, 6_000, 1_000])
        #expect(slices.map(\.hasChildren) == [true, false, false])
        let inFood = Stats.expensesBySubcategory(of: slices[0], all, in: month(2026, 5))
        #expect(inFood.map(\.name) == ["Snacks", "Other"])
        #expect(inFood.map(\.amountMinor) == [10_000, 3_000])
    }

    @Test("Insights and the pie agree on where the money went", arguments: [true, false])
    func insightsAgree(includeGiving: Bool) throws {
        let food = book.category("Food"), snacks = book.category("Snacks", in: food)
        let charity = book.category("Charity", isGiving: true)
        book.expense(100, day(2026, 5, 1), snacks)
        book.expense(40, day(2026, 7, 1), charity)
        book.expense(40, day(2026, 8, 1))
        let all = try book.transactions()
        let snapshot = InsightsSnapshot.make(transactions: all, accounts: [], categories: [food, snacks, charity], now: day(2026, 12, 1))
        let insights = snapshot.slices(in: 2026, includeGiving: includeGiving)
        let pie = Stats.expensesByCategory(all, in: Stats.year(containing: day(2026, 6, 1)), includeGiving: includeGiving)
        #expect(insights.map(\.id) == pie.map(\.id))
        #expect(insights.map(\.name) == pie.map(\.name))
        #expect(insights.map(\.colorHex) == pie.map(\.colorHex))
        #expect(insights.map(\.amountMinor) == pie.map(\.amountMinor))
        #expect(insights.map(\.categoryID) == pie.map(\.categoryID))
        #expect(insights.map(\.hasChildren) == pie.map(\.hasChildren))
    }

    @Test("A budget counts its sub-categories, for its month or year")
    func budgets() throws {
        let food = book.category("Food"), snacks = book.category("Snacks", in: food), home = book.category("Home")
        book.expense(100, day(2026, 5, 1), snacks)
        book.expense(30, day(2026, 4, 1), food)
        book.expense(500, day(2026, 5, 1), home)
        func budget(_ amount: Int, _ category: MoneyCategory, _ period: BudgetPeriod = .monthly) -> Budget {
            let budget = Budget(name: category.name, amountMinor: amount * 100, period: period)
            book.context.insert(budget)
            budget.category = category
            return budget
        }
        let monthly = budget(1_000, food), yearly = budget(12_000, food, .yearly), inside = budget(200, snacks)
        let all = try book.transactions()
        #expect(Stats.spent(on: monthly, all, now: day(2026, 5, 20)) == 10_000)
        #expect(Stats.spent(on: yearly, all, now: day(2026, 5, 20)) == 13_000)
        // The one inside Food is already covered by Food's own.
        #expect(Stats.monthlyBudget([monthly, inside, budget(2_400, home, .yearly)]) == 120_000)
        monthly.isArchived = true
        #expect(Stats.monthlyBudget([monthly, inside]) == 20_000)
    }
}

@MainActor
@Suite("The gift bucket")
struct GivingTests {
    let book = TestBook()

    @Test("The share is rounded to whole øre", arguments: [(100_000, 10.0, 10_000), (333, 10.0, 33), (335, 10.0, 34), (100, 0.0, 0)])
    func share(amount: Int, percent: Double, share: Int) {
        #expect(Giving.share(of: amount, percent: percent) == share)
    }

    @Test("Incomes fill it, gifts empty it, and a gift paid back goes in again")
    func summary() throws {
        let charity = book.category("Charity", isGiving: true), church = book.category("Church", in: charity)
        book.income(10_000, day(2025, 12, 1), give: 10)
        book.expense(300, day(2025, 12, 5), church)
        book.expense(-100, day(2026, 1, 5), church)
        book.expense(500, day(2026, 1, 6), book.category("Food"))
        let all = try book.transactions()
        let total = Giving.summary(all)
        #expect(total.setAside == 100_000)
        #expect(total.given == 20_000)
        #expect(total.left == 80_000)
        #expect(Giving.summary(all, in: Stats.year(containing: day(2026, 6, 1))).left == 10_000)
        #expect(Giving.movements(all).map(\.balanceAfter) == [80_000, 70_000, 100_000])
    }

    @Test("Only the giving part of a divided expense counts")
    func divided() throws {
        let charity = book.category("Charity", isGiving: true)
        let t = book.expense(100, day(2026, 1, 5))
        t.setCategoryParts([(charity, 4_000), (book.category("Food"), 6_000)], in: book.context)
        #expect(Giving.summary(try book.transactions()).given == 4_000)
    }
}
