import Foundation
import SwiftData
import Testing

@MainActor
@Suite("Accounts and net worth")
struct AccountTests {
    let book = TestBook()

    private func netWorth(now: Date = day(2026, 12, 26)) throws -> [Int] {
        InsightsSnapshot.make(transactions: try book.transactions(), accounts: try book.accounts(), categories: [], now: now)
            .netWorth.map { $0.amount / 100 }
    }

    @Test("The balance is the opening balance, plus what came in, minus what went out")
    func balance() throws {
        let main = book.account("Main", 1_000), savings = book.account("Savings")
        book.income(500, day(2026, 2, 1), to: main)
        book.expense(200, day(2026, 2, 2), from: main)
        book.expense(-50, day(2026, 2, 3), from: main)      // money back
        book.transfer(300, day(2026, 2, 4), from: main, to: savings)
        try book.context.save()
        #expect(main.balanceMinor == 105_000)
        #expect(savings.balanceMinor == 30_000)
        #expect(main.allTransactions.count == 4)
        #expect(savings.allTransactions.map { $0.signedAmount(for: savings) } == [30_000])
    }

    @Test("A transfer is ticked off separately on each account")
    func ticks() {
        let main = book.account("Main"), savings = book.account("Savings")
        let t = book.transfer(300, day(2026, 2, 4), from: main, to: savings)
        t.setChecked(true, in: savings)
        #expect(t.isChecked(in: savings))
        #expect(!t.isChecked(in: main))
    }

    @Test("Deleting an account takes its transfers too, and the warning names the other accounts")
    func delete() throws {
        let old = book.account("Old"), main = book.account("Main"), cash = book.account("Cash")
        book.account("Untouched")
        book.transfer(100, day(2026, 1, 5), from: old, to: main)
        book.transfer(40, day(2026, 1, 6), from: cash, to: old)
        try book.context.save()
        #expect(old.transferPartners.map(\.name) == ["Cash", "Main"])
        book.context.remove(old)
        #expect(try book.transactions().isEmpty)
        #expect(main.balanceMinor == 0)
    }

    @Test("Deleting a category keeps its transactions, but not its sub-categories and budgets")
    func deleteCategory() throws {
        let food = book.category("Food"), snacks = book.category("Snacks", in: food)
        let budget = Budget(name: "Snacks", amountMinor: 100)
        book.context.insert(budget)
        budget.category = snacks
        let t = book.expense(20, day(2026, 1, 5), snacks)
        try book.context.save()
        book.context.remove(food)
        try book.context.save()
        #expect(try book.context.fetchCount(FetchDescriptor<MoneyCategory>()) == 0)
        #expect(try book.context.fetchCount(FetchDescriptor<Budget>()) == 0)
        #expect(t.category == nil)
        #expect(t.categoryTitle == "Uncategorized")
    }

    @Test("Archiving an emptied account doesn't change the net worth of any month")
    func archiveEmpty() throws {
        let old = book.account("Old", 50_000), main = book.account("Main")
        book.transfer(50_000, day(2026, 6, 10), from: old, to: main)
        old.isArchived = true
        #expect(try netWorth() == Array(repeating: 50_000, count: 12))
    }

    @Test("What is left in an archived account leaves the month after it was last used")
    func archiveWithMoney() throws {
        let old = book.account("Old", 1_000)
        book.account("Main", 500)
        book.income(200, day(2026, 3, 5), to: old)
        old.isArchived = true
        #expect(try netWorth(now: day(2026, 6, 1)) == [1_500, 1_500, 1_700, 500, 500, 500])
    }

    @Test("Only accounts included in the total count")
    func notIncluded() throws {
        book.account("Main", 500)
        book.account("Not mine", 9_000).includeInTotals = false
        #expect(try netWorth().last == 500)
    }

    @Test("Accounts in another currency are left out, unless they are the only ones")
    func currencies() throws {
        let main = book.account("Main", 500), euro = book.account("Euro", 1_000, currency: "EUR")
        #expect(try netWorth().last == 500)
        #expect(Account.counted([main, euro]).leftOut.map(\.name) == ["Euro"])
        let onlyEuro = Account.counted([euro])
        #expect(onlyEuro.currency == "EUR")
        #expect(onlyEuro.accounts.count == 1)
        main.currencyCode = "KR"     // typed in an earlier version
        #expect(Account.counted([main, euro]).leftOut.map(\.name) == ["Euro"])
    }
}
