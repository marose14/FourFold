import Foundation

/// The kind of account money lives in (or is owed on), in the order of their sections (`AccountGroup`).
enum AccountType: String, Codable, CaseIterable, Identifiable {
    case checking      // debit: everyday / spending account
    case cash
    case creditCard
    case savings
    case loan          // mortgage, student loan, car loan …
    case investment
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .checking: return L("Debit")
        case .savings: return L("Savings")
        case .creditCard: return L("Credit card")
        case .loan: return L("Loan")
        case .cash: return L("Cash")
        case .investment: return L("Investment")
        case .other: return L("Other")
        }
    }

    var symbol: String {
        switch self {
        case .checking: return "creditcard.fill"
        case .savings: return "banknote.fill"
        case .creditCard: return "creditcard.fill"
        case .loan: return "building.columns.fill"
        case .cash: return "dollarsign.circle.fill"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .other: return "tray.fill"
        }
    }

    /// Liability accounts normally have a negative balance (money you owe).
    var isLiability: Bool { self == .creditCard || self == .loan }

    /// The section the account is shown in, on the Accounts screen and when choosing an account.
    var group: AccountGroup {
        switch self {
        case .checking, .cash: return .debit
        case .creditCard: return .credit
        case .savings: return .savings
        case .loan: return .loans
        case .investment, .other: return .other
        }
    }
}

/// The sections accounts are sorted into, in display order.
enum AccountGroup: String, CaseIterable, Identifiable {
    case debit
    case credit
    case savings
    case loans
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .debit: return L("Debit")
        case .credit: return L("Credit")
        case .savings: return L("Savings")
        case .loans: return L("Loans")
        case .other: return L("Investment & other")
        }
    }
}

/// What a transaction does to your money.
/// - expense: money leaves `account` (a part you get back goes into `toAccount`)
/// - income: money arrives in `account`
/// - transfer: money moves from `account` to `toAccount` (not counted as income/expense)
enum TransactionKind: String, Codable, CaseIterable, Identifiable {
    case expense
    case income
    case transfer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expense: return L("Expense")
        case .income: return L("Income")
        case .transfer: return L("Transfer")
        }
    }

    var pluralTitle: String {
        switch self {
        case .expense: return L("Expenses")
        case .income: return L(LocalizedStringResource("income.plural", defaultValue: "Income"))
        case .transfer: return L("Transfers")
        }
    }
}

enum CategoryKind: String, Codable, CaseIterable, Identifiable {
    case expense
    case income

    var id: String { rawValue }
    var title: String { self == .expense ? L("Expense") : L("Income") }
}

enum BudgetPeriod: String, Codable, CaseIterable, Identifiable {
    case monthly
    case yearly

    var id: String { rawValue }
    var title: String { self == .monthly ? L("Monthly") : L("Yearly") }
}
