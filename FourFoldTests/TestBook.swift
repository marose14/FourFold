import Foundation
import SwiftData
import Testing

// The tests run on their own, without opening the app: they are built together with the app's code (all of it
// except `FourFoldApp.swift`) and use a database that is only in memory. So they never touch your own data or settings.
// Run them with ⌘U in Xcode, on a simulator.

/// An empty set of books to try things in. Amounts are in whole kroner here, unless the name says `minor`.
@MainActor
final class TestBook {
    let container = Persistence.makeContainer(inMemory: true)
    var context: ModelContext { container.mainContext }

    init() { LanguageSetting.shared.choose(.english) }

    @discardableResult
    func account(_ name: String, _ opening: Int = 0, type: AccountType = .checking, currency: String = "NOK",
                 from date: Date = day(2026, 1, 1)) -> Account {
        let account = Account(name: name, type: type, openingBalanceMinor: opening * 100, openingDate: date, currencyCode: currency)
        context.insert(account)
        return account
    }

    @discardableResult
    func category(_ name: String, in parent: MoneyCategory? = nil, kind: CategoryKind = .expense, order: Int = 0,
                  isGiving: Bool = false, isArchived: Bool = false) -> MoneyCategory {
        let category = MoneyCategory(name: name, kind: kind, sortOrder: order)
        context.insert(category)
        category.parent = parent
        category.isGiving = isGiving
        category.isArchived = isArchived
        return category
    }

    @discardableResult
    func expense(_ amount: Int, _ date: Date, _ category: MoneyCategory? = nil, from account: Account? = nil,
                 payee: String = "") -> MoneyTransaction {
        let t = MoneyTransaction(date: date, amountMinor: amount * 100, kind: .expense, payee: payee)
        context.insert(t)
        t.account = account
        t.category = category
        return t
    }

    @discardableResult
    func income(_ amount: Int, _ date: Date, to account: Account? = nil, give percent: Double = 0) -> MoneyTransaction {
        let t = MoneyTransaction(date: date, amountMinor: amount * 100, kind: .income)
        context.insert(t)
        t.account = account
        t.givePercent = percent
        return t
    }

    @discardableResult
    func transfer(_ amount: Int, _ date: Date, from: Account, to: Account) -> MoneyTransaction {
        let t = MoneyTransaction(date: date, amountMinor: amount * 100, kind: .transfer)
        context.insert(t)
        t.account = from
        t.toAccount = to
        return t
    }

    /// A bill added on its first due date.
    func bill(_ amount: Int?, from start: Date, every frequency: BillFrequency = .monthly,
              kind: TransactionKind = .expense) -> RecurringBill {
        let bill = RecurringBill(name: "", kind: kind, amountMinor: amount.map { $0 * 100 }, startDate: start)
        bill.everyCount = frequency.count
        bill.everyUnitRaw = frequency.unit.rawValue
        bill.createdAt = start
        context.insert(bill)
        return bill
    }

    @discardableResult
    func pay(_ bill: RecurringBill, due: Date, _ amount: Int) -> MoneyTransaction {
        let t = expense(amount, due)
        t.billID = bill.id
        t.billDueDate = Calendar.current.startOfDay(for: due)
        return t
    }

    /// Every transaction, oldest first (as the pages have them).
    func transactions() throws -> [MoneyTransaction] {
        try context.save()
        return try context.fetch(FetchDescriptor<MoneyTransaction>(sortBy: [SortDescriptor(\.date)]))
    }

    func accounts() throws -> [Account] {
        try context.save()
        return try context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.name)]))
    }
}

/// Midday, so a test never depends on the time of day.
func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

func month(_ year: Int, _ month: Int) -> DateInterval { Stats.month(containing: day(year, month, 15)) }
