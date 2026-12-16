import Foundation
import SwiftData

// MARK: - Mortgage group

/// A mortgage: one loan (credit) account and the category its interest is booked in,
/// e.g. "House mortgage" = the House mortgage account + Housing › Mortgage interest.
/// Shown together on the mortgage page: how the debt is paid back, and what the interest costs.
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
    /// Running totals from the first month shown.
    let paidBackSoFar: Int
    let interestSoFar: Int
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

    /// The part of an expense booked in the interest category (or one of its sub-categories).
    static func interest(in t: MoneyTransaction, category: MoneyCategory) -> Int {
        guard t.kind == .expense else { return 0 }
        return t.categoryParts
            .filter { $0.category?.id == category.id || $0.category?.parent?.id == category.id }
            .reduce(0) { $0 + $1.amountMinor }
    }

    /// Month by month, from `from` (or the first month with anything to show) to this month.
    static func history(account: Account?, category: MoneyCategory?, transactions: [MoneyTransaction],
                        from: Date? = nil, now: Date = .now) -> MortgageHistory {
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

        let firstDate = ([account?.openingDate].compactMap { $0 }
                         + flows.map(\.date) + interests.map(\.date)).min() ?? now
        let start = monthStart(max(from ?? firstDate, firstDate))
        let end = monthStart(now)

        let opening = account?.openingBalanceMinor ?? 0
        let debtAtStart = -(opening + flows.filter { $0.date < start }.reduce(0) { $0 + $1.amount })
        var result: [MortgageMonth] = []
        var paidSoFar = 0
        var interestSoFar = 0
        var month = start
        var guardCount = 0
        while month <= end, guardCount < 1200 {
            guardCount += 1
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            let balance = opening + flows.filter { $0.date < next }.reduce(0) { $0 + $1.amount }
            let paid = flows.filter { $0.date >= month && $0.date < next && $0.amount > 0 }.reduce(0) { $0 + $1.amount }
            let interest = interests.filter { $0.date >= month && $0.date < next }.reduce(0) { $0 + $1.amount }
            paidSoFar += paid
            interestSoFar += interest
            result.append(MortgageMonth(monthStart: month, debt: -balance, paidBack: paid, interest: interest,
                                        paidBackSoFar: paidSoFar, interestSoFar: interestSoFar))
            month = next
        }
        return MortgageHistory(months: result, debtAtStart: debtAtStart)
    }

    private static func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }
}
