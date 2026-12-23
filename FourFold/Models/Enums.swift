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
        case .checking: return "Debit"
        case .savings: return "Savings"
        case .creditCard: return "Credit card"
        case .loan: return "Loan"
        case .cash: return "Cash"
        case .investment: return "Investment"
        case .other: return "Other"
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
        case .debit: return "Debit"
        case .credit: return "Credit"
        case .savings: return "Savings"
        case .loans: return "Loans"
        case .other: return "Investment & other"
        }
    }
}

/// What a transaction does to your money.
/// - expense: money leaves `account`
/// - income: money arrives in `account`
/// - transfer: money moves from `account` to `toAccount` (not counted as income/expense)
enum TransactionKind: String, Codable, CaseIterable, Identifiable {
    case expense
    case income
    case transfer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expense: return "Expense"
        case .income: return "Income"
        case .transfer: return "Transfer"
        }
    }
}

enum CategoryKind: String, Codable, CaseIterable, Identifiable {
    case expense
    case income

    var id: String { rawValue }
    var title: String { self == .expense ? "Expense" : "Income" }
}

enum BudgetPeriod: String, Codable, CaseIterable, Identifiable {
    case monthly
    case yearly

    var id: String { rawValue }
    var title: String { self == .monthly ? "Monthly" : "Yearly" }
}
