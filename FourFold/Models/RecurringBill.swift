import Foundation
import SwiftData

// MARK: - Recurring bill

/// Something paid (or received) every month, e.g. rent, Netflix or salary: a ready-made
/// expense, income or transfer (e.g. monthly saving) that is due each month on the day of `startDate`.
///
/// Paying it creates an ordinary `MoneyTransaction` with `billID` / `billDueDate` set, so a month
/// counts as paid as long as that transaction exists. A month can also be marked as paid without a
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
    /// The price each month, in minor units. nil when the price varies (typed in when paying).
    var amountMinor: Int? = nil
    /// The first due date. It is then due every month on the same day
    /// (on the last day of shorter months, for the 29th–31st).
    var startDate: Date = Date()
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
    /// "2026-12=85000;2027-01=91000", month → minor units.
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

    // MARK: Price per month

    private static func monthKey(_ date: Date) -> String {
        String(Bills.key(date).prefix(7))   // "2026-12"
    }

    private var monthPrices: [String: Int] {
        var result: [String: Int] = [:]
        for item in monthPricesRaw.split(separator: ";") {
            let pieces = item.split(separator: "=")
            if pieces.count == 2, let value = Int(pieces[1]) { result[String(pieces[0])] = value }
        }
        return result
    }

    /// The price set for the month of `due` only, if any.
    func plannedPrice(for due: Date) -> Int? {
        monthPrices[Self.monthKey(due)]
    }

    /// Sets (or with nil, removes) the price for the month of `due`.
    func setPlannedPrice(_ price: Int?, for due: Date) {
        var prices = monthPrices
        prices[Self.monthKey(due)] = price
        monthPricesRaw = prices.keys.sorted().map { "\($0)=\(prices[$0]!)" }.joined(separator: ";")
    }

    /// What the bill costs in the month of `due`: that month's planned price, else the fixed price.
    /// nil when the price varies and nothing is planned for that month.
    func price(for due: Date) -> Int? {
        plannedPrice(for: due) ?? amountMinor
    }

    // MARK: Marked as paid

    private var markedPaidKeys: Set<String> {
        Set(markedPaidRaw.split(separator: ",").map(String.init))
    }

    func isMarkedPaid(_ dueDate: Date) -> Bool {
        markedPaidKeys.contains(Bills.key(dueDate))
    }

    func setMarkedPaid(_ paid: Bool, _ dueDate: Date) {
        var keys = markedPaidKeys
        if paid { keys.insert(Bills.key(dueDate)) } else { keys.remove(Bills.key(dueDate)) }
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

    /// The bill's due date in the month containing `date`, or nil before the bill starts.
    static func dueDate(of bill: RecurringBill, inMonthOf date: Date) -> Date? {
        let start = calendar.startOfDay(for: bill.startDate)
        guard let month = calendar.dateInterval(of: .month, for: date),
              let startMonth = calendar.dateInterval(of: .month, for: start),
              month.start >= startMonth.start else { return nil }
        let wantedDay = calendar.component(.day, from: start)
        let daysInMonth = calendar.range(of: .day, in: .month, for: month.start)?.count ?? 28
        return calendar.date(byAdding: .day, value: min(wantedDay, daysInMonth) - 1, to: month.start)
    }

    /// Every due date of the bill from `from` up to and including `through`.
    static func dueDates(of bill: RecurringBill, from: Date, through: Date) -> [Date] {
        var dates: [Date] = []
        guard var month = calendar.dateInterval(of: .month, for: max(from, bill.startDate))?.start else { return [] }
        while month <= through {
            if let due = dueDate(of: bill, inMonthOf: month), due >= calendar.startOfDay(for: from), due <= through {
                dates.append(due)
            }
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return dates
    }

    /// The transaction that paid the bill on this due date, if any.
    static func payment(of bill: RecurringBill, due: Date, in transactions: [MoneyTransaction]) -> MoneyTransaction? {
        transactions.first { t in
            t.billID == bill.id && t.billDueDate.map { calendar.isDate($0, inSameDayAs: due) } == true
        }
    }

    static func isPaid(_ bill: RecurringBill, due: Date, in transactions: [MoneyTransaction]) -> Bool {
        bill.isMarkedPaid(due) || payment(of: bill, due: due, in: transactions) != nil
    }

    /// The first day a missing payment counts as overdue: the start of the month the bill was added in,
    /// or its start date if that is later. Earlier months are skipped (adding rent that started two years
    /// ago doesn't give 24 overdue bills), but this month's counts even if its day has passed.
    static func trackedFrom(_ bill: RecurringBill) -> Date {
        let addedMonth = calendar.dateInterval(of: .month, for: bill.createdAt)?.start ?? bill.createdAt
        return calendar.startOfDay(for: max(bill.startDate, addedMonth))
    }

    /// One unpaid month of a bill.
    struct Due: Identifiable {
        let bill: RecurringBill
        let date: Date
        var id: String { "\(bill.id.uuidString)-\(key(date))" }
    }

    /// Unpaid bills due today or earlier, oldest first.
    static func overdue(_ bills: [RecurringBill], transactions: [MoneyTransaction], today: Date = .now) -> [Due] {
        let end = calendar.startOfDay(for: today)
        guard !bills.isEmpty else { return [] }
        // Every (bill, due day) that has a payment, found in one pass: checking each due date
        // against all transactions was slow with many bills and transactions.
        var paid = Set<String>()
        for t in transactions {
            guard let billID = t.billID, let due = t.billDueDate else { continue }
            paid.insert("\(billID.uuidString)-\(key(due))")
        }
        return bills.flatMap { bill in
            dueDates(of: bill, from: trackedFrom(bill), through: end)
                .filter { !bill.isMarkedPaid($0) && !paid.contains("\(bill.id.uuidString)-\(key($0))") }
                .map { Due(bill: bill, date: $0) }
        }
        .sorted { ($0.date, $0.bill.name) < ($1.date, $1.bill.name) }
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
