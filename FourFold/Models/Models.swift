import Foundation
import SwiftData

// MARK: - Design notes
//
// • Every amount is stored as an Int in *minor units* (øre / cents):
//   kr 123,45 is stored as 12345. This avoids floating-point rounding errors.
// • `kind` decides a transaction's direction. Amounts are positive, except that an expense may be negative:
//   money back (a refund, a friend paying their share), which lowers what was spent in its category.
// • Enums are stored as their raw String value (e.g. `typeRaw`) with a typed
//   computed property next to it. This keeps the database simple, makes queries
//   reliable and keeps the backup format readable.
// • Every record has a stable `id: UUID`, used by export/import to match records.
// • All properties have default values, which keeps future migrations (and an
//   optional iCloud sync later) painless.

// MARK: - Account

@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var typeRaw: String = AccountType.checking.rawValue
    /// ISO 4217 code, e.g. "NOK".
    var currencyCode: String = "NOK"
    /// Balance on `openingDate`, in minor units. Use a negative number for debt.
    var openingBalanceMinor: Int = 0
    var openingDate: Date = Date()
    /// Bank or lender, e.g. "DNB".
    var institution: String = ""
    /// Credit limit for credit cards, in minor units.
    var creditLimitMinor: Int? = nil
    /// Annual interest rate in percent, e.g. 4.5.
    var interestRate: Double? = nil
    var colorHex: String = "56656F"
    /// Include this account in the net worth total.
    var includeInTotals: Bool = true
    /// Holds what you paid for others until you get it back (see `Owed`). Its balance is what they owe you.
    var isOwedToMe: Bool = false
    var isArchived: Bool = false
    var sortOrder: Int = 0
    var notes: String = ""
    var createdAt: Date = Date()

    /// Transactions where money leaves (expense / transfer out) or arrives (income) in this account.
    @Relationship(deleteRule: .cascade, inverse: \MoneyTransaction.account)
    var transactions: [MoneyTransaction]? = []

    /// Transfers where this account is the receiving side, and expenses with a part you get back into it.
    @Relationship(deleteRule: .cascade, inverse: \MoneyTransaction.toAccount)
    var incomingTransfers: [MoneyTransaction]? = []

    init(name: String,
         type: AccountType,
         openingBalanceMinor: Int = 0,
         openingDate: Date = .now,
         currencyCode: String = "NOK",
         colorHex: String = "56656F",
         sortOrder: Int = 0) {
        self.id = UUID()
        self.name = name
        self.typeRaw = type.rawValue
        self.openingBalanceMinor = openingBalanceMinor
        self.openingDate = openingDate
        self.currencyCode = currencyCode
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.createdAt = .now
    }

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }

    /// Its icon: that of its type, or of money others owe you.
    var symbol: String { isOwedToMe ? "person.2.fill" : type.symbol }

    /// The accounts counted in the total and the net worth. Amounts in different currencies can't be added without
    /// an exchange rate, which the app doesn't have, so only accounts in `currency` count and the rest are `leftOut`.
    /// Archived accounts are among them: they count in the past (see `InsightsSnapshot`).
    static func counted(_ accounts: [Account]) -> (accounts: [Account], leftOut: [Account], currency: String) {
        let included = accounts.filter(\.includeInTotals)
        let active = included.filter { !$0.isArchived }
        let codes = (active.isEmpty ? included : active).map { Money.code(for: $0.currencyCode) }
        // Kroner as in the rest of the app, unless there is no such account: then the currency most of them have.
        var currency = "NOK"
        if !codes.isEmpty, !codes.contains(currency) {
            let times = Dictionary(codes.map { ($0, 1) }, uniquingKeysWith: +)
            currency = times.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? currency
        }
        let isCounted = { (account: Account) in Money.code(for: account.currencyCode) == currency }
        return (included.filter(isCounted), included.filter { !isCounted($0) }, currency)
    }

    /// Current balance = opening balance + everything in − everything out.
    var balanceMinor: Int {
        var total = openingBalanceMinor
        for t in transactions ?? [] {
            switch t.kind {
            case .income: total += t.amountMinor
            case .expense, .transfer: total -= t.amountMinor
            }
        }
        for t in incomingTransfers ?? [] { total += t.movedMinor }
        return total
    }

    /// All transactions touching this account, newest first.
    /// Same-day transactions keep a fixed order (newest added first), so rows don't swap places.
    var allTransactions: [MoneyTransaction] {
        let incoming = (incomingTransfers ?? []).filter { $0.movedMinor != 0 }
        return ((transactions ?? []) + incoming).sorted {
            ($0.date, $0.createdAt, $0.id.uuidString) > ($1.date, $1.createdAt, $1.id.uuidString)
        }
    }
}

// MARK: - Category

@Model
final class MoneyCategory {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = CategoryKind.expense.rawValue
    /// SF Symbol name.
    var symbol: String = "tag.fill"
    var colorHex: String = "CDB4B8"
    var isArchived: Bool = false
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    /// Expenses in this category (and its sub-categories) are given from the giving bucket.
    var isGiving: Bool = false

    /// Optional parent, so you can have e.g. Food › Groceries.
    var parent: MoneyCategory?

    @Relationship(deleteRule: .cascade, inverse: \MoneyCategory.parent)
    var children: [MoneyCategory]? = []

    /// Deleting a category keeps its transactions (they become uncategorized).
    @Relationship(deleteRule: .nullify, inverse: \MoneyTransaction.category)
    var transactions: [MoneyTransaction]? = []

    @Relationship(deleteRule: .cascade, inverse: \Budget.category)
    var budgets: [Budget]? = []

    /// Parts of split transactions in this category. Deleting the category keeps the parts (uncategorized).
    @Relationship(deleteRule: .nullify, inverse: \CategorySplit.category)
    var splits: [CategorySplit]? = []

    init(name: String, kind: CategoryKind, symbol: String = "tag.fill", colorHex: String = "CDB4B8", sortOrder: Int = 0) {
        self.id = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.symbol = symbol
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.createdAt = .now
    }

    var kind: CategoryKind {
        get { CategoryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    /// "Food › Groceries"
    var fullName: String {
        if let parent { return "\(parent.name) › \(name)" }
        return name
    }

    /// Money is put in the sub-categories when there are any. What was put here before they were made
    /// stays, and is shown as "Other".
    var hasSubcategories: Bool { (children ?? []).contains { !$0.isArchived } }

    /// The top-level category (self if it has no parent).
    var root: MoneyCategory { parent ?? self }
}

// MARK: - Transaction

/// Named `MoneyTransaction` because SwiftUI already has a type called `Transaction`.
@Model
final class MoneyTransaction {
    var id: UUID = UUID()
    var date: Date = Date()
    /// In minor units; `kind` decides the direction. Positive, except that an expense may be negative:
    /// money back, which goes into the account and lowers what was spent in the category.
    var amountMinor: Int = 0
    var kindRaw: String = TransactionKind.expense.rawValue
    /// Who you paid / who paid you, e.g. "Rema 1000".
    var payee: String = ""
    var note: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    /// Incomes only: the share (in percent, e.g. 10) set aside in the giving bucket.
    /// The whole amount still goes into the account.
    var givePercent: Double = 0
    /// Ticked off against the statement of `account` (to find differences with the bank or card).
    var isChecked: Bool = false
    /// Expenses only: the part you get back. It is moved to `toAccount` and not counted as your own spending (see `Owed`).
    /// `amountMinor` is still all that was paid from `account`.
    var owedMinor: Int = 0
    /// Repayments only: what the money was for, "<id>=<amount>;…" (see `repays`).
    var repaysRaw: String = ""
    /// Ticked off against the statement of `toAccount`.
    /// A transfer shows up on two statements, so each side has its own mark.
    var isCheckedOnToAccount: Bool = false
    /// Set when this transaction pays a recurring bill: which bill (`RecurringBill.id`) …
    var billID: UUID? = nil
    /// … and which month's due date it pays (start of that day). Deleting the transaction makes it unpaid again.
    var billDueDate: Date? = nil

    /// The account money leaves (expense, transfer) or arrives in (income).
    var account: Account?
    /// Transfers: the receiving account. Expenses: the account for the part you get back, if any.
    var toAccount: Account?
    /// Not used for transfers, and nil when the transaction is split across categories (see `splits`).
    var category: MoneyCategory?

    /// When the amount is divided across categories (e.g. a grocery receipt with food, soap and snacks):
    /// one part per category, adding up to `amountMinor` without the part you get back. Empty for an ordinary transaction.
    /// It is still one transaction on the account; only the category reports see the parts.
    @Relationship(deleteRule: .cascade, inverse: \CategorySplit.transaction)
    var splits: [CategorySplit]? = []

    /// The picture or PDF of the receipt, if one was added. Deleted together with the transaction.
    @Relationship(deleteRule: .cascade, inverse: \Receipt.transaction)
    var receipt: Receipt? = nil

    init(date: Date = .now, amountMinor: Int = 0, kind: TransactionKind = .expense, payee: String = "", note: String = "") {
        self.id = UUID()
        self.date = date
        self.amountMinor = amountMinor
        self.kindRaw = kind.rawValue
        self.payee = payee
        self.note = note
        self.createdAt = .now
        self.updatedAt = .now
    }

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    /// Whether this transaction is ticked off on `account`'s statement.
    func isChecked(in account: Account) -> Bool {
        isReceivingSide(of: account) ? isCheckedOnToAccount : isChecked
    }

    func setChecked(_ checked: Bool, in account: Account) {
        if isReceivingSide(of: account) {
            isCheckedOnToAccount = checked
        } else {
            isChecked = checked
        }
    }

    private func isReceivingSide(of account: Account) -> Bool {
        movedMinor != 0 && toAccount?.id == account.id && self.account?.id != account.id
    }

    /// The amount as seen from one account: negative when money leaves it.
    func signedAmount(for account: Account) -> Int {
        switch kind {
        case .income: return amountMinor
        case .expense: return isReceivingSide(of: account) ? movedMinor : -amountMinor
        case .transfer:
            return toAccount?.id == account.id ? amountMinor : -amountMinor
        }
    }

    /// The name shown in lists: the payee, else the description (note), else the category.
    var displayTitle: String {
        if !payee.isEmpty { return payee }
        let description = note.firstLine
        if !description.isEmpty { return description }
        if kind == .transfer {
            if !repaysRaw.isEmpty { return L(LocalizedStringResource("owed.paidBack", defaultValue: "Paid back")) }
            return "\(account?.name ?? "?") → \(toAccount?.name ?? "?")"
        }
        return categoryTitle
    }

    // MARK: Categories (one, or split across several)

    /// One category's share of a transaction.
    struct CategoryPart {
        let category: MoneyCategory?
        let amountMinor: Int
    }

    /// An expense with a negative amount: money that came back.
    var isMoneyBack: Bool { kind == .expense && amountMinor < 0 }

    /// True when the amount is divided across categories.
    var isSplit: Bool { !(splits ?? []).isEmpty }

    /// The split parts in the order they were entered.
    var sortedSplits: [CategorySplit] {
        (splits ?? []).sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
    }

    /// What this transaction adds to each category: one part with the whole amount (without what you get back),
    /// or one part per category when it is split. Category reports, budgets and giving use this.
    var categoryParts: [CategoryPart] {
        guard isSplit else { return [CategoryPart(category: category, amountMinor: kind == .expense ? spentMinor : amountMinor)] }
        return sortedSplits.map { CategoryPart(category: $0.category, amountMinor: $0.amountMinor) }
    }

    /// "Groceries", or for a split one "Groceries & Household" / "Groceries, Household & Snacks" / "Groceries +3".
    var categoryTitle: String {
        guard isSplit else { return category?.name ?? L("Uncategorized") }
        return MoneyCategory.title(of: sortedSplits.map { $0.category?.name ?? L("Uncategorized") })
    }

    /// "Food › Groceries", or "Split in 3 categories".
    var categoryFullName: String {
        guard isSplit else { return category?.fullName ?? L("Uncategorized") }
        return L("Split in \((splits ?? []).count) categories")
    }

    /// Replaces the category with these parts. One part makes it an ordinary transaction again.
    /// Parts with no amount are left out. Does not change `amountMinor`.
    func setCategoryParts(_ parts: [(category: MoneyCategory?, amountMinor: Int)], in context: ModelContext) {
        for old in splits ?? [] { context.delete(old) }
        splits = []
        let kept = parts.filter { $0.amountMinor != 0 }
        if kept.count <= 1 {
            category = kept.first?.category ?? parts.first?.category
            return
        }
        category = nil
        for (index, part) in kept.enumerated() {
            let split = CategorySplit(category: part.category, amountMinor: part.amountMinor, sortOrder: index)
            context.insert(split)
            split.transaction = self
        }
    }

    /// Keeps `file` as this transaction's receipt instead of the one it had; nil removes it.
    func setReceipt(_ file: ReceiptFile?, in context: ModelContext) {
        if let old = receipt {
            receipt = nil
            context.delete(old)
        }
        guard let file else { return }
        let new = Receipt(file: file)
        context.insert(new)
        receipt = new
    }
}

// MARK: - Category split

/// One category's share of a split transaction, e.g. kr 120 of a kr 640 grocery receipt in Household.
@Model
final class CategorySplit {
    var id: UUID = UUID()
    /// In minor units, with the same sign as the transaction's amount. The parts add up to it (without what you get back).
    var amountMinor: Int = 0
    /// The order the parts were entered in.
    var sortOrder: Int = 0

    var category: MoneyCategory?
    var transaction: MoneyTransaction?

    init(category: MoneyCategory?, amountMinor: Int, sortOrder: Int = 0) {
        self.id = UUID()
        self.category = category
        self.amountMinor = amountMinor
        self.sortOrder = sortOrder
    }
}

// MARK: - Receipt

/// The receipt of a transaction: a picture or a PDF.
@Model
final class Receipt {
    var id: UUID = UUID()
    /// The file itself. Kept next to the database and only read when the receipt is opened,
    /// so lists of transactions stay fast.
    @Attribute(.externalStorage) var data: Data = Data()
    var kindRaw: String = ReceiptFile.Kind.jpeg.rawValue
    var createdAt: Date = Date()

    var transaction: MoneyTransaction?

    init(file: ReceiptFile) {
        self.id = file.id
        self.data = file.data
        self.kindRaw = file.kind.rawValue
        self.createdAt = .now
    }

    var file: ReceiptFile {
        ReceiptFile(id: id, data: data, kind: ReceiptFile.Kind(rawValue: kindRaw) ?? .jpeg)
    }
}

// MARK: - Budget

/// A spending limit for a category (including its sub-categories) per month or year.
@Model
final class Budget {
    var id: UUID = UUID()
    var name: String = ""
    var amountMinor: Int = 0
    var periodRaw: String = BudgetPeriod.monthly.rawValue
    var startDate: Date = Date()
    /// No longer used (the home screen shows the giving bucket); kept so old data still opens.
    var showOnHome: Bool = false
    var createdAt: Date = Date()
    /// Hidden on the Budgets tab unless "Show archived" is on.
    var isArchived: Bool = false

    var category: MoneyCategory?

    init(name: String, amountMinor: Int, period: BudgetPeriod = .monthly, showOnHome: Bool = false) {
        self.id = UUID()
        self.name = name
        self.amountMinor = amountMinor
        self.periodRaw = period.rawValue
        self.showOnHome = showOnHome
        self.startDate = .now
        self.createdAt = .now
    }

    var period: BudgetPeriod {
        get { BudgetPeriod(rawValue: periodRaw) ?? .monthly }
        set { periodRaw = newValue.rawValue }
    }
}
