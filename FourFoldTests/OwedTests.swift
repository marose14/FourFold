import Foundation
import SwiftData
import Testing

@MainActor
@Suite("Money you get back")
struct OwedTests {
    let book = TestBook()

    private func owedAccount() -> Account {
        let account = book.account("Owed to me", type: .other)
        account.isOwedToMe = true
        return account
    }

    /// An expense with a part you get back.
    @discardableResult
    private func dinner(_ amount: Int, back: Int, _ date: Date, _ category: MoneyCategory? = nil,
                        from account: Account, into owed: Account) -> MoneyTransaction {
        let t = book.expense(amount, date, category, from: account)
        t.setOwed(back * 100, in: owed)
        return t
    }

    @Test("The whole price leaves the account, and the part you get back goes into the other")
    func balances() throws {
        let main = book.account("Main", 1_000), owed = owedAccount()
        let t = dinner(900, back: 600, day(2026, 3, 5), from: main, into: owed)
        try book.context.save()
        #expect(main.balanceMinor == 10_000)
        #expect(owed.balanceMinor == 60_000)
        #expect(t.signedAmount(for: main) == -90_000)
        #expect(t.signedAmount(for: owed) == 60_000)
        #expect(owed.allTransactions.map(\.id) == [t.id])
        t.setChecked(true, in: owed)
        #expect(!t.isChecked(in: main))
    }

    @Test("Only your own share is counted as spent, in the totals, the category and the budget")
    func spending() throws {
        let main = book.account("Main"), owed = owedAccount(), food = book.category("Food"), fun = book.category("Fun", order: 1)
        dinner(900, back: 600, day(2026, 3, 5), food, from: main, into: owed)
        let divided = dinner(500, back: 100, day(2026, 3, 6), from: main, into: owed)
        divided.setCategoryParts([(food, 30_000), (fun, 10_000)], in: book.context)
        dinner(200, back: 200, day(2026, 3, 7), fun, from: main, into: owed)     // all of it
        let all = try book.transactions(), march = month(2026, 3)
        #expect(Stats.totals(all, in: march).expenses == 70_000)
        #expect(Stats.spent(in: food, all, during: march) == 60_000)
        #expect(Stats.expensesByCategory(all, in: march).map(\.amountMinor) == [60_000, 10_000])
    }

    @Test("Net worth falls by your own share only, and not again when you are paid back")
    func netWorth() throws {
        let main = book.account("Main", 1_000), owed = owedAccount()
        dinner(900, back: 600, day(2026, 3, 5), from: main, into: owed)
        try book.context.save()
        Owed.payBack(60_000, for: Owed.waiting(in: owed), from: owed, to: main, on: day(2026, 4, 5), in: book.context)
        let snapshot = InsightsSnapshot.make(transactions: try book.transactions(), accounts: try book.accounts(),
                                             categories: [], now: day(2026, 5, 1))
        #expect(snapshot.netWorth.map { $0.amount / 100 } == [1_000, 1_000, 700, 700, 700])
        #expect(Stats.totals(try book.transactions(), in: month(2026, 4)) == (0, 0))
    }

    @Test("Being paid back in parts, and undoing it")
    func payBack() throws {
        let main = book.account("Main", 5_000), owed = owedAccount()
        let first = dinner(900, back: 600, day(2026, 3, 5), from: main, into: owed)
        let second = dinner(300, back: 150, day(2026, 3, 6), from: main, into: owed)
        try book.context.save()
        #expect(Owed.waiting(in: owed).map(\.leftMinor) == [60_000, 15_000])

        // Only for the second one, although the first is older.
        let later = Owed.items(in: owed).filter { $0.id == second.id }
        Owed.payBack(15_000, for: later, from: owed, to: main, on: day(2026, 3, 8), in: book.context)
        try book.context.save()
        #expect(Owed.waiting(in: owed).map(\.id) == [first.id])

        // One of the friends pays for the first.
        let part = Owed.payBack(20_000, for: Owed.waiting(in: owed), from: owed, to: main, on: day(2026, 3, 9), in: book.context)
        try book.context.save()
        #expect(part.displayTitle == "Paid back")
        #expect(Owed.waiting(in: owed).map(\.leftMinor) == [40_000])
        #expect(owed.balanceMinor == 40_000)
        #expect(main.balanceMinor == 415_000)

        book.context.remove(part)
        try book.context.save()
        #expect(Owed.waiting(in: owed).map(\.leftMinor) == [60_000])
    }

    @Test("An ordinary transfer out pays back the oldest first, after what was owed from the start")
    func ordinaryTransfer() throws {
        let main = book.account("Main", 5_000), owed = owedAccount()
        owed.openingBalanceMinor = 10_000
        dinner(900, back: 600, day(2026, 3, 5), from: main, into: owed)
        dinner(300, back: 150, day(2026, 3, 6), from: main, into: owed)
        book.transfer(750, day(2026, 3, 7), from: owed, to: main)
        try book.context.save()
        #expect(Owed.items(in: owed).map(\.leftMinor) == [0, 10_000])
        #expect(owed.balanceMinor == 10_000)
    }

    @Test("What is left is the balance, also after an expense that was paid back is made smaller")
    func addsUp() throws {
        let main = book.account("Main", 5_000), owed = owedAccount()
        let first = dinner(900, back: 600, day(2026, 3, 5), from: main, into: owed)
        dinner(900, back: 500, day(2026, 3, 6), from: main, into: owed)
        try book.context.save()
        Owed.payBack(60_000, for: Array(Owed.waiting(in: owed).prefix(1)), from: owed, to: main, on: day(2026, 3, 9), in: book.context)
        first.setOwed(40_000, in: owed)
        try book.context.save()
        #expect(Owed.waiting(in: owed).map(\.leftMinor) == [30_000])
        #expect(owed.balanceMinor == 30_000)
    }

    @Test("Deleting the account keeps the expenses, as your own spending")
    func deleteAccount() throws {
        let main = book.account("Main", 5_000), owed = owedAccount(), food = book.category("Food"), fun = book.category("Fun")
        dinner(900, back: 600, day(2026, 3, 5), food, from: main, into: owed)
        dinner(500, back: 100, day(2026, 3, 6), from: main, into: owed)
            .setCategoryParts([(food, 30_000), (fun, 10_000)], in: book.context)
        try book.context.save()
        #expect(owed.transferPartners.isEmpty)
        book.context.remove(owed)
        let all = try book.transactions()
        #expect(all.count == 2)
        #expect(main.balanceMinor == 360_000)
        #expect(Stats.totals(all, in: month(2026, 3)).expenses == 140_000)
        #expect(all.map { $0.categoryParts.reduce(0) { $0 + $1.amountMinor } } == [90_000, 50_000])
    }

    @Test("Deleting the account it was paid from takes the expense away from both")
    func deletePayingAccount() throws {
        let main = book.account("Main"), owed = owedAccount()
        dinner(900, back: 600, day(2026, 3, 5), from: main, into: owed)
        try book.context.save()
        #expect(main.transferPartners.map(\.name) == ["Owed to me"])
        book.context.remove(main)
        #expect(try book.transactions().isEmpty)
        #expect(owed.balanceMinor == 0)
    }

    @Test("A backup keeps what you get back and what was paid back")
    func backup() throws {
        let main = book.account("Main", 5_000), owed = owedAccount()
        dinner(900, back: 600, day(2026, 3, 5), from: main, into: owed)
        try book.context.save()
        Owed.payBack(20_000, for: Owed.waiting(in: owed), from: owed, to: main, on: day(2026, 3, 9), in: book.context)
        try book.context.save()

        let new = TestBook()
        let file = try BackupService.decode(BackupService.encode(BackupService.makeBackup(from: book.context)))
        try BackupService.restore(file, into: new.context, mode: .replace)
        let restored = try #require(try new.accounts().first { $0.isOwedToMe })
        #expect(Owed.items(in: restored).map(\.leftMinor) == [40_000])
        #expect(try new.accounts().map(\.balanceMinor) == [430_000, 40_000])

        let csv = String(decoding: try BackupService.transactionsCSV(from: book.context), as: UTF8.self).split(separator: "\n")
        #expect(csv.map { $0.split(separator: ",", omittingEmptySubsequences: false).last } == ["to_account_amount", "600.00", "200.00"])
    }

    @Test("The price page adds up with the part you get back")
    func splitAmounts() {
        let food = book.category("Food"), fun = book.category("Fun")
        func split(_ total: String, _ a: String, _ b: String, back: String) -> SplitAmounts {
            SplitAmounts(categories: [food, fun], totalText: total, partTexts: [food.id: a, fun.id: b], owed: ("Owed to me", back))
        }
        #expect(split("900", "200", "100", back: "300 + 300").status == .done(90_000))
        #expect(split("", "200", "100", back: "600").status == .done(90_000))
        #expect(split("900", "200", "100", back: "").status == .left(60_000))
        #expect(split("900", "200", "200", back: "600").status == .tooMuch(10_000))
        #expect(split("900", "", "", back: "900").status == .done(90_000))
        #expect(split("900", "300", "", back: "600").status == .missing("Fun"))
        #expect(split("900", "200", "100", back: "-600").status == .notANumber("Owed to me"))
    }

    @Test("Dividing in the same proportions always adds up")
    func divide() {
        #expect(Money.divide(300, like: [600, 300]) == [200, 100])
        #expect(Money.divide(100, like: [1, 1, 1]) == [34, 33, 33])
        #expect(Money.divide(0, like: [600, 300]) == [0, 0])
    }

    @Test("The account is one of the first ones, and is added once for those who had the app already")
    func defaultAccount() throws {
        let name = "OwedTests", preferences = try #require(UserDefaults(suiteName: name))
        preferences.removePersistentDomain(forName: name)
        defer { preferences.removePersistentDomain(forName: name) }
        book.account("Main")
        #expect(SeedData.addOwedAccountOnce(in: book.context, preferences: preferences))
        let added = try #require(try book.accounts().first { $0.isOwedToMe })
        #expect(added.name == "Owed to me")
        book.context.remove(added)
        #expect(!SeedData.addOwedAccountOnce(in: book.context, preferences: preferences))
        #expect(try book.accounts().map(\.name) == ["Main"])

        let new = TestBook()
        SeedData.insertDefaults(into: new.context)
        #expect(try new.accounts().filter(\.isOwedToMe).count == 1)
    }

    @Test("A version 14 database keeps everything")
    func fromVersion14() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.store")
        do {
            let schema = Schema(versionedSchema: SchemaV14.self)
            let old = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let main = SchemaV11.Account(), savings = SchemaV11.Account(), t = SchemaV11.MoneyTransaction()
            main.name = "Main"
            savings.name = "Savings"
            t.kindRaw = "transfer"
            t.amountMinor = 12_300
            for account in [main, savings] { old.mainContext.insert(account) }
            old.mainContext.insert(t)
            t.account = main
            t.toAccount = savings
            try old.mainContext.save()
        }
        let schema = Schema(versionedSchema: SchemaV15.self)
        let new = try ModelContainer(for: schema, migrationPlan: FourFoldMigrationPlan.self,
                                     configurations: [ModelConfiguration(schema: schema, url: url)])
        try withExtendedLifetime(new) {
            let accounts = try new.mainContext.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.name)]))
            #expect(accounts.map(\.balanceMinor) == [-12_300, 12_300])
            #expect(accounts.allSatisfy { !$0.isOwedToMe })
            #expect(try new.mainContext.fetch(FetchDescriptor<MoneyTransaction>()).map(\.owedMinor) == [0])
        }
    }
}
