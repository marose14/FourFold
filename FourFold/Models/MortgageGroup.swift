import Foundation
import SwiftData

// MARK: - Mortgage group

/// A mortgage: one loan (credit) account and the category its interest is booked in,
/// e.g. "House mortgage" = the House mortgage account + Housing › Mortgage interest.
/// Shown together on the mortgage page: how the debt is paid back, and what the interest costs.
/// Income categories can be added too (e.g. rent received while the place is let out): that
/// income counts against the interest, so the page shows what the home really cost (net).
///
/// The account and category are stored by id (like recurring bills), so deleting either one
/// simply leaves the group without it.
@Model
final class MortgageGroup {
    var id: UUID = UUID()
    var name: String = ""
    var accountID: UUID? = nil
    var categoryID: UUID? = nil
    var createdAt: Date = Date()
    /// Income categories that count against the mortgage: "uuid,uuid". Empty: none.
    var incomeCategoryIDsRaw: String = ""

    init(name: String, accountID: UUID?, categoryID: UUID?) {
        self.id = UUID()
        self.name = name
        self.accountID = accountID
        self.categoryID = categoryID
        self.createdAt = .now
    }

    func account(in accounts: [Account]) -> Account? {
        accounts.first { $0.id == accountID }
    }

    func category(in categories: [MoneyCategory]) -> MoneyCategory? {
        categories.first { $0.id == categoryID }
    }

    var incomeCategoryIDs: Set<UUID> {
        get { Set(incomeCategoryIDsRaw.split(separator: ",").compactMap { UUID(uuidString: String($0)) }) }
        set { incomeCategoryIDsRaw = newValue.map(\.uuidString).sorted().joined(separator: ",") }
    }

    /// The income categories that still exist, in the categories' order.
    func incomeCategories(in categories: [MoneyCategory]) -> [MoneyCategory] {
        let ids = incomeCategoryIDs
        return categories.filter { ids.contains($0.id) }
    }
}

// MARK: - Calculations

/// One month of a mortgage.
struct MortgageMonth: Identifiable {
    let monthStart: Date
    /// What is owed at the end of the month (positive = debt).
    let debt: Int
    /// Money put into the loan account this month (repayments).
    let paidBack: Int
    /// Spent in the interest category this month.
    let interest: Int
    /// Income in the mortgage's income categories this month (e.g. rent received).
    let income: Int
    /// Running totals from the first month shown.
    let paidBackSoFar: Int
    let interestSoFar: Int
    let incomeSoFar: Int
    /// What the home cost: interest minus income (negative when the income was more).
    var netCost: Int { interest - income }
    var netCostSoFar: Int { interestSoFar - incomeSoFar }
    var id: Date { monthStart }
}

/// A mortgage's months, and what was owed before the first one.
struct MortgageHistory {
    let months: [MortgageMonth]
    /// What was owed at the start of the first month (to show how much has been paid off since).
    let debtAtStart: Int

    var debtNow: Int { months.last?.debt ?? debtAtStart }
    var paidBack: Int { months.last?.paidBackSoFar ?? 0 }
    var interest: Int { months.last?.interestSoFar ?? 0 }
    var income: Int { months.last?.incomeSoFar ?? 0 }
    var netCost: Int { interest - income }

    /// Share of the starting debt paid off since, 0…1 (nil when nothing was owed).
    var paidOffShare: Double? {
        guard debtAtStart > 0 else { return nil }
        return min(max(Double(debtAtStart - debtNow) / Double(debtAtStart), 0), 1)
    }
}

enum Mortgages {
    private static var calendar: Calendar { Calendar.current }

    /// Money into (+) or out of (−) the account from one transaction; 0 if it doesn't touch it.
    /// Into a loan is a repayment; out of it is more borrowing (or interest charged to the loan).
    static func flow(_ t: MoneyTransaction, account: Account) -> Int {
        var amount = 0
        if t.account?.id == account.id {
            switch t.kind {
            case .income: amount += t.amountMinor
            case .expense, .transfer: amount -= t.amountMinor
            }
        }
        if t.kind == .transfer, t.toAccount?.id == account.id {
            amount += t.amountMinor
        }
        return amount
    }

    /// Mortgage payments over some months, split into the usual monthly repayment and extra payments.
    struct Payments {
        /// Per month: the part that counts as a regular repayment.
        let regular: [Int]
        /// Everything paid on top of the usual repayment in these months.
        let extra: Int
        /// The usual monthly repayment (0 when nothing was paid).
        let usual: Int
        var regularTotal: Int { regular.reduce(0, +) }
    }

    /// A month counts as regular when it is at most this much above the usual repayment
    /// (so a slightly bigger month is not called an extra payment).
    static let extraTolerance = 1.25

    /// Splits each month's payments into the regular repayment and extra payments.
    /// The usual repayment is the median of the months with a payment, so a few big extra
    /// payments don't change it. A month up to 25 % above it counts in full; in a bigger month
    /// only the usual amount counts, and the rest is an extra payment.
    static func split(_ totals: [Int]) -> Payments {
        let paid = totals.filter { $0 > 0 }.sorted()
        guard !paid.isEmpty else { return Payments(regular: totals.map { _ in 0 }, extra: 0, usual: 0) }
        let middle = paid.count / 2
        let usual = paid.count % 2 == 1 ? paid[middle] : (paid[middle - 1] + paid[middle]) / 2
        var extra = 0
        let regular = totals.map { total -> Int in
            guard total > 0 else { return 0 }
            if Double(total) <= Double(usual) * extraTolerance { return total }
            extra += total - usual
            return usual
        }
        return Payments(regular: regular, extra: extra, usual: usual)
    }

    /// The payments in `months`, split into regular and extra. What is usual is judged from the 12 months
    /// up to the last of them, so an extra payment in January isn't taken for the usual one.
    static func payments(in months: [Date], groups: [MortgageGroup], transactions: [MoneyTransaction]) -> Payments {
        guard let last = months.last else { return split([]) }
        let earlier = (0..<max(12 - months.count, 0)).reversed().compactMap {
            Calendar.current.date(byAdding: .month, value: -(months.count + $0), to: last)
        }
        let totals = repaymentsByMonth(groups: groups, transactions: transactions, months: earlier + months)
        let whole = split(totals)
        let regular = Array(whole.regular.suffix(months.count))
        return Payments(regular: regular,
                        extra: totals.suffix(months.count).reduce(0, +) - regular.reduce(0, +),
                        usual: whole.usual)
    }

    /// Money paid into the mortgage accounts in each month of `months` (first day of each month):
    /// transfers into them and income straight into them. A transfer from one mortgage account to
    /// another doesn't count (the money stays with the mortgages).
    static func repaymentsByMonth(groups: [MortgageGroup], transactions: [MoneyTransaction],
                                  months: [Date]) -> [Int] {
        let loanIDs = Set(groups.compactMap(\.accountID))
        guard !loanIDs.isEmpty, let first = months.first else { return months.map { _ in 0 } }
        let calendar = Calendar.current
        var byMonth: [Date: Int] = [:]
        for t in transactions where t.date >= first {
            let amount: Int
            switch t.kind {
            case .transfer:
                guard let to = t.toAccount?.id, loanIDs.contains(to),
                      !(t.account.map { loanIDs.contains($0.id) } ?? false) else { continue }
                amount = t.amountMinor
            case .income:
                guard let account = t.account?.id, loanIDs.contains(account) else { continue }
                amount = t.amountMinor
            case .expense:
                continue
            }
            if let month = calendar.dateInterval(of: .month, for: t.date)?.start {
                byMonth[month, default: 0] += amount
            }
        }
        return months.map { byMonth[$0] ?? 0 }
    }

    /// The part of an expense booked in the interest category (or one of its sub-categories).
    static func interest(in t: MoneyTransaction, category: MoneyCategory) -> Int {
        guard t.kind == .expense else { return 0 }
        return t.categoryParts
            .filter { $0.category?.id == category.id || $0.category?.parent?.id == category.id }
            .reduce(0) { $0 + $1.amountMinor }
    }

    /// Month by month, from `from` (or the first month with anything to show) to this month.
    /// The part of an income booked in one of the income categories (or their sub-categories).
    static func income(in t: MoneyTransaction, categories ids: Set<UUID>) -> Int {
        guard t.kind == .income, !ids.isEmpty else { return 0 }
        return t.categoryParts
            .filter { part in
                guard let c = part.category else { return false }
                return ids.contains(c.id) || c.parent.map { ids.contains($0.id) } == true
            }
            .reduce(0) { $0 + $1.amountMinor }
    }

    static func history(account: Account?, category: MoneyCategory?, incomeCategoryIDs: Set<UUID> = [],
                        transactions: [MoneyTransaction], from: Date? = nil, now: Date = .now) -> MortgageHistory {
        let flows: [(date: Date, amount: Int)] = account.map { account in
            transactions.compactMap { t in
                let amount = flow(t, account: account)
                return amount == 0 ? nil : (t.date, amount)
            }
        } ?? []
        let interests: [(date: Date, amount: Int)] = category.map { category in
            transactions.compactMap { t in
                let amount = interest(in: t, category: category)
                return amount == 0 ? nil : (t.date, amount)
            }
        } ?? []

        let incomes: [(date: Date, amount: Int)] = transactions.compactMap { t in
            let amount = income(in: t, categories: incomeCategoryIDs)
            return amount == 0 ? nil : (t.date, amount)
        }

        let firstDate = ([account?.openingDate].compactMap { $0 }
                         + flows.map(\.date) + interests.map(\.date) + incomes.map(\.date)).min() ?? now
        let start = monthStart(max(from ?? firstDate, firstDate))
        let end = monthStart(now)

        let opening = account?.openingBalanceMinor ?? 0
        let debtAtStart = -(opening + flows.filter { $0.date < start }.reduce(0) { $0 + $1.amount })
        var result: [MortgageMonth] = []
        var paidSoFar = 0
        var interestSoFar = 0
        var incomeSoFar = 0
        var month = start
        var guardCount = 0
        while month <= end, guardCount < 1200 {
            guardCount += 1
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            let balance = opening + flows.filter { $0.date < next }.reduce(0) { $0 + $1.amount }
            let paid = flows.filter { $0.date >= month && $0.date < next && $0.amount > 0 }.reduce(0) { $0 + $1.amount }
            let interest = interests.filter { $0.date >= month && $0.date < next }.reduce(0) { $0 + $1.amount }
            let income = incomes.filter { $0.date >= month && $0.date < next }.reduce(0) { $0 + $1.amount }
            paidSoFar += paid
            interestSoFar += interest
            incomeSoFar += income
            result.append(MortgageMonth(monthStart: month, debt: -balance, paidBack: paid, interest: interest,
                                        income: income, paidBackSoFar: paidSoFar, interestSoFar: interestSoFar,
                                        incomeSoFar: incomeSoFar))
            month = next
        }
        return MortgageHistory(months: result, debtAtStart: debtAtStart)
    }

    private static func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }
}
