import Foundation
import SwiftData

// MARK: - Recurring bill

/// Something paid (or received) again and again, e.g. rent, Netflix or salary: a ready-made
/// expense, income or transfer (e.g. monthly saving) that is due on `startDate` and then as often as
/// `frequency` says.
///
/// Paying it creates an ordinary `MoneyTransaction` with `billID` / `billDueDate` set, so a due date
/// counts as paid as long as that transaction exists. It can also be marked as paid without a
/// transaction (e.g. when it was already added by hand), see `markedPaidRaw`.
///
/// The account and categories are stored by id rather than as relationships: deleting an account
/// or category then simply leaves the bill without it, and the bill never touches their data.
@Model
final class RecurringBill {
    var id: UUID = UUID()
    /// No longer set: the description (`note`) is the bill's title. Kept for bills made before that.
    var name: String = ""
    /// `TransactionKind.expense`, `.income` or `.transfer`.
    var kindRaw: String = TransactionKind.expense.rawValue
    /// The price each time, in minor units. nil when the price varies (typed in when paying).
    var amountMinor: Int? = nil
    /// The first due date. The next ones are counted from it, see `frequency`
    /// (on the last day of shorter months, for the 29th–31st).
    var startDate: Date = Date()
    /// How often it comes: every `everyCount` days, weeks, months or years (`BillFrequency.Unit`).
    var everyCount: Int = 1
    var everyUnitRaw: String = BillFrequency.Unit.month.rawValue
    /// When the due dates were last moved by changing the bill. nil if they never were.
    var scheduleSetAt: Date? = nil
    /// The account money leaves (expense, transfer) or arrives in (income).
    var accountID: UUID? = nil
    /// Transfers only: the account the money goes to.
    var toAccountID: UUID? = nil
    /// The categories, in order, with each one's part of the price when the bill is divided:
    /// "<category id>=<amount in minor units>;…". Amounts are 0 when the price varies.
    var categoryPartsRaw: String = ""
    /// Incomes only: the share set aside in the giving bucket, in percent.
    var givePercent: Double = 0
    /// Description, e.g. "Netflix": the bill's title, copied to each payment.
    var note: String = ""
    var createdAt: Date = Date()
    /// Due dates marked as paid without a transaction: "2026-12-01,2027-01-01".
    var markedPaidRaw: String = ""
    /// The price planned for single months, overriding `amountMinor` (or filling in a varying price):
    /// "2026-12=85000;2027-01=91000", month → minor units. Bills that can come more than once in a month
    /// have the due date instead of the month: "2026-12-14=85000".
    var monthPricesRaw: String = ""

    init(name: String, kind: TransactionKind, amountMinor: Int?, startDate: Date) {
        self.id = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.amountMinor = amountMinor
        self.startDate = Calendar.current.startOfDay(for: startDate)
        self.createdAt = .now
    }

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var categoryKind: CategoryKind { kind == .income ? .income : .expense }

    var isTransfer: Bool { kind == .transfer }

    var hasFixedPrice: Bool { amountMinor != nil }

    /// The button that pays it: PAY for expenses, ADD for income, MOVE for transfers.
    var payTitle: String {
        switch kind {
        case .income: return L("Add")
        case .transfer: return L("Move")
        case .expense: return L("Pay")
        }
    }

    // MARK: Schedule

    var frequency: BillFrequency {
        BillFrequency(count: max(everyCount, 1), unit: BillFrequency.Unit(rawValue: everyUnitRaw) ?? .month)
    }

    /// Sets when the bill is due. When the old due dates' payments no longer match the new ones, dates before
    /// today must not turn up as unpaid (see `Bills.trackedFrom`). Another day in the same months still
    /// matches (see `covers`), so then nothing is skipped: a month that really is unpaid stays unpaid.
    func setSchedule(start: Date, frequency new: BillFrequency) {
        let start = Calendar.current.startOfDay(for: start)
        let movesDates: Bool
        if new.isWithinMonth {
            movesDates = start != startDate
        } else {
            // Every second month, or once a year: starting in another month changes which months it comes in.
            let isEveryMonth = new.unit == .month && new.count == 1
            movesDates = !isEveryMonth && !Calendar.current.isDate(start, equalTo: startDate, toGranularity: .month)
        }
        if new != frequency || movesDates { scheduleSetAt = .now }
        startDate = start
        everyCount = new.count
        everyUnitRaw = new.unit.rawValue
    }

    /// Whether what was paid for the due date `paidDay` counts for `due` (both as `Bills.key`). Normally that is
    /// the same day, but a bill that comes at most once a month can have been moved to another day since:
    /// then December's payment is still December's.
    /// Payments from before the frequency was changed only count for their own day: one week's payment
    /// is not the whole month's.
    func covers(_ due: String, paidDay: String) -> Bool {
        if paidDay == due { return true }
        guard !frequency.isWithinMonth, paidDay.prefix(7) == due.prefix(7) else { return false }
        guard let scheduleSetAt else { return true }
        return paidDay >= Bills.key(scheduleSetAt)
    }

    // MARK: Categories

    struct Part: Equatable {
        var categoryID: UUID
        /// 0 when the price varies.
        var amountMinor: Int
    }

    var parts: [Part] {
        get {
            categoryPartsRaw.split(separator: ";").compactMap { item in
                let pieces = item.split(separator: "=")
                guard let first = pieces.first, let id = UUID(uuidString: String(first)) else { return nil }
                let amount = pieces.count > 1 ? Int(pieces[1]) ?? 0 : 0
                return Part(categoryID: id, amountMinor: amount)
            }
        }
        set {
            categoryPartsRaw = newValue.map { "\($0.categoryID.uuidString)=\($0.amountMinor)" }.joined(separator: ";")
        }
    }

    /// The bill's categories that still exist, in order.
    func categories(in all: [MoneyCategory]) -> [MoneyCategory] {
        parts.compactMap { part in all.first { $0.id == part.categoryID } }
    }

    /// "Food", "Food & Household", "Food, Household & Snacks", "Food +3".
    func categoryTitle(in all: [MoneyCategory]) -> String {
        let names = categories(in: all).map(\.name)
        switch names.count {
        case 0: return L("Uncategorized")
        case 1: return names[0]
        case 2: return "\(names[0]) & \(names[1])"
        case 3: return "\(names[0]), \(names[1]) & \(names[2])"
        default: return "\(names[0]) +\(names.count - 1)"
        }
    }

    /// The title in the bills list: the description ("Netflix"), else the categories
    /// (for a transfer: "Transfer").
    /// (`name` is only set on bills made before the description became the title.)
    func displayName(in all: [MoneyCategory]) -> String {
        let description = note.split(separator: "\n").first.map(String.init) ?? ""
        if !description.isEmpty { return description }
        if !name.isEmpty { return name }
        return isTransfer ? TransactionKind.transfer.title : categoryTitle(in: all)
    }

    /// Transfers: "Everyday → Savings".
    func transferRoute(in accounts: [Account]) -> String {
        let from = accounts.first { $0.id == accountID }?.name ?? "?"
        let to = accounts.first { $0.id == toAccountID }?.name ?? "?"
        return "\(from) → \(to)"
    }

    // MARK: Price per due date

    /// "2026-12", or "2026-12-14" when the bill can come more than once in a month.
    private func priceKey(_ due: Date) -> String {
        frequency.isWithinMonth ? Bills.key(due) : String(Bills.key(due).prefix(7))
    }

    private var monthPrices: [String: Int] {
        var result: [String: Int] = [:]
        for item in monthPricesRaw.split(separator: ";") {
            let pieces = item.split(separator: "=")
            if pieces.count == 2, let value = Int(pieces[1]) { result[String(pieces[0])] = value }
        }
        return result
    }

    /// The price set for `due` only, if any.
    func plannedPrice(for due: Date) -> Int? {
        monthPrices[priceKey(due)]
    }

    /// Sets (or with nil, removes) the price for `due` only.
    func setPlannedPrice(_ price: Int?, for due: Date) {
        var prices = monthPrices
        prices[priceKey(due)] = price
        monthPricesRaw = prices.keys.sorted().map { "\($0)=\(prices[$0]!)" }.joined(separator: ";")
    }

    /// What the bill costs on `due`: the price planned for it, else the fixed price.
    /// nil when the price varies and nothing is planned.
    func price(for due: Date) -> Int? {
        plannedPrice(for: due) ?? amountMinor
    }

    // MARK: Marked as paid

    private var markedPaidKeys: Set<String> {
        Set(markedPaidRaw.split(separator: ",").map(String.init))
    }

    func isMarkedPaid(_ dueDate: Date) -> Bool {
        let due = Bills.key(dueDate)
        return markedPaidKeys.contains { covers(due, paidDay: $0) }
    }

    func setMarkedPaid(_ paid: Bool, _ dueDate: Date) {
        var keys = markedPaidKeys
        let due = Bills.key(dueDate)
        if paid { keys.insert(due) } else { keys = keys.filter { !covers(due, paidDay: $0) } }
        markedPaidRaw = keys.sorted().joined(separator: ",")
    }
}

// MARK: - Due dates and payments

enum Bills {
    private static var calendar: Calendar { Calendar.current }

    /// "2026-12-14", the day a due date falls on.
    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The bill's due dates in the month containing `date`. Empty before it starts, and in the months it skips.
    static func dueDates(of bill: RecurringBill, inMonthOf date: Date) -> [Date] {
        guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
        return dueDates(of: bill, from: month.start, through: month.end.addingTimeInterval(-1))
    }

    /// Every due date of the bill from `from` up to and including `through`.
    static func dueDates(of bill: RecurringBill, from: Date, through: Date) -> [Date] {
        Array(bill.frequency.dates(startingAt: bill.startDate, from: from).prefix { $0 <= through })
    }

    static func isDue(_ bill: RecurringBill, on day: Date) -> Bool {
        nextDueDate(of: bill, from: day).map { calendar.isDate($0, inSameDayAs: day) } == true
    }

    /// The first due date on or after `day`.
    static func nextDueDate(of bill: RecurringBill, from day: Date) -> Date? {
        bill.frequency.dates(startingAt: bill.startDate, from: day).first { _ in true }
    }

    /// The transaction that paid the bill on this due date, if any
    /// (or in its month, when the bill was moved to another day after that, see `RecurringBill.covers`).
    static func payment(of bill: RecurringBill, due: Date, in transactions: [MoneyTransaction]) -> MoneyTransaction? {
        let payments = transactions.filter { $0.billID == bill.id && $0.billDueDate != nil }
        guard !payments.isEmpty else { return nil }
        let day = key(due)
        return payments.first { $0.billDueDate.map(key) == day }
            ?? payments.first { t in t.billDueDate.map { bill.covers(day, paidDay: key($0)) } == true }
    }

    static func isPaid(_ bill: RecurringBill, due: Date, in transactions: [MoneyTransaction]) -> Bool {
        bill.isMarkedPaid(due) || payment(of: bill, due: due, in: transactions) != nil
    }

    /// The first day a missing payment counts as overdue: the start of the month the bill was added in (or its
    /// due dates were changed), or its start date if that is later. Earlier months are skipped (adding rent that
    /// started two years ago doesn't give 24 overdue bills), but this month's counts even if its day has passed.
    /// A bill that comes every few days or weeks counts from the day itself, so it doesn't start with several overdue.
    static func trackedFrom(_ bill: RecurringBill) -> Date {
        let added = bill.scheduleSetAt ?? bill.createdAt
        let first = bill.frequency.isWithinMonth ? added : calendar.dateInterval(of: .month, for: added)?.start ?? added
        return calendar.startOfDay(for: max(bill.startDate, first))
    }

    /// One unpaid due date of a bill.
    struct Due: Identifiable {
        let bill: RecurringBill
        let date: Date
        var id: String { "\(bill.id.uuidString)-\(key(date))" }
    }

    /// Unpaid bills due today or earlier, oldest first.
    static func overdue(_ bills: [RecurringBill], transactions: [MoneyTransaction], today: Date = .now) -> [Due] {
        let end = calendar.startOfDay(for: today)
        guard !bills.isEmpty else { return [] }
        // The due days each bill has a payment for, found in one pass: checking each due date
        // against all transactions was slow with many bills and transactions.
        var paid: [UUID: Set<String>] = [:]
        for t in transactions {
            guard let billID = t.billID, let due = t.billDueDate else { continue }
            paid[billID, default: []].insert(key(due))
        }
        return bills.flatMap { bill in
            let paidDays = paid[bill.id] ?? []
            return dueDates(of: bill, from: trackedFrom(bill), through: end)
                .filter { due in
                    let day = key(due)
                    if paidDays.contains(day) || bill.isMarkedPaid(due) { return false }
                    return !paidDays.contains { bill.covers(day, paidDay: $0) }
                }
                .map { Due(bill: bill, date: $0) }
        }
        .sorted { ($0.date, $0.bill.name) < ($1.date, $1.bill.name) }
    }

    /// What a month's bills come to: expenses and transfers (income is money coming in, so not counted).
    struct MonthTotal: Equatable {
        /// Paid and not paid, in minor units.
        var totalMinor = 0
        var leftMinor = 0
        /// The part of the total that is transfers.
        var transfersMinor = 0
        /// Not paid, with a price that varies and isn't planned, so not in the sums.
        var withoutPrice = 0
    }

    /// Paid ones count with what was really paid. Dates from before a bill was added are left out unless they were paid.
    static func total(of bills: [RecurringBill], inMonthOf month: Date, transactions: [MoneyTransaction]) -> MonthTotal {
        var result = MonthTotal()
        for bill in bills where bill.kind != .income {
            for due in dueDates(of: bill, inMonthOf: month) {
                let status = status(of: bill, due: due, transactions: transactions)
                if status == .untracked { continue }
                let paidAmount = payment(of: bill, due: due, in: transactions)?.amountMinor
                guard let amount = paidAmount ?? bill.price(for: due) else {
                    if status != .paid { result.withoutPrice += 1 }
                    continue
                }
                result.totalMinor += amount
                if status != .paid { result.leftMinor += amount }
                if bill.isTransfer { result.transfersMinor += amount }
            }
        }
        return result
    }

    enum Status {
        case paid
        /// Not paid, and the due date has passed (or is today).
        case due
        /// Not paid, due later.
        case upcoming
        /// Not paid, but from before the bill was added, so not counted as overdue.
        case untracked
    }

    static func status(of bill: RecurringBill, due: Date, transactions: [MoneyTransaction], today: Date = .now) -> Status {
        if isPaid(bill, due: due, in: transactions) { return .paid }
        if due > calendar.startOfDay(for: today) { return .upcoming }
        return due >= trackedFrom(bill) ? .due : .untracked
    }
}
