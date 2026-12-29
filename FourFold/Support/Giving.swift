import Foundation

/// The giving bucket: how much you are supposed to give. It is not an account and not a budget.
///
/// Every movement comes from a transaction, so money always comes from (or goes to) a real account:
/// - In: each income puts its `givePercent` share in the bucket (1 000 kr at 10 % → +100 kr).
///   The whole income still goes into its account.
/// - Out: an expense in a giving category (`MoneyCategory.isGiving`, or a sub-category of one)
///   takes its full amount out of the bucket, as well as out of the account it is paid from.
///   A negative expense there (a gift paid back) puts it back.
/// - Left to give = in − out, over all time, so what is left carries over to next year.
enum Giving {
    struct Summary {
        var setAside = 0
        var given = 0
        var left: Int { setAside - given }
    }

    /// One change to the bucket, with the bucket's balance right after it.
    struct Movement: Identifiable {
        let transaction: MoneyTransaction
        /// Positive into the bucket, negative out of it.
        let amount: Int
        let balanceAfter: Int
        var id: UUID { transaction.id }
    }

    /// The share of `amountMinor` to give at `percent`, rounded to whole øre.
    static func share(of amountMinor: Int, percent: Double) -> Int {
        Int((Double(amountMinor) * percent / 100).rounded())
    }

    static func isGiving(_ category: MoneyCategory?) -> Bool {
        guard let category else { return false }
        return category.isGiving || (category.parent?.isGiving ?? false)
    }

    /// How much `transaction` changes the bucket: + an income's share, − a gift, 0 for anything else.
    static func change(by transaction: MoneyTransaction) -> Int {
        switch transaction.kind {
        case .income: return share(of: transaction.amountMinor, percent: transaction.givePercent)
        case .expense:
            // Only the Giving part of a split expense comes from the bucket.
            return -transaction.categoryParts.filter { isGiving($0.category) }.reduce(0) { $0 + $1.amountMinor }
        default: return 0
        }
    }

    /// Totals for the bucket, optionally limited to an interval (e.g. this year).
    static func summary(_ transactions: some Collection<MoneyTransaction>, in interval: DateInterval? = nil) -> Summary {
        var result = Summary()
        for t in transactions where interval.map({ Stats.isInside(t.date, $0) }) ?? true {
            let change = change(by: t)
            // A gift that was paid back lowers what was given; it is not new money set aside.
            if t.kind == .income { result.setAside += change } else { result.given -= change }
        }
        return result
    }

    /// Every change to the bucket, newest first, with the running balance.
    static func movements(_ transactions: [MoneyTransaction]) -> [Movement] {
        var balance = 0
        var result: [Movement] = []
        for t in transactions.sorted(by: { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }) {
            let change = change(by: t)
            guard change != 0 else { continue }
            balance += change
            result.append(Movement(transaction: t, amount: change, balanceAfter: balance))
        }
        return result.reversed()
    }
}

/// Small settings kept on the phone (not in the database).
enum Preferences {
    /// True once the welcome is done and the categories and accounts are there (also read in `LanguageSetting`).
    static let hasStartedKey = "hasSeededDefaults"
    /// The account for money others owe you has been added, so it isn't added again (see `SeedData.addOwedAccountOnce`).
    static let hasOwedAccountKey = "hasOwedAccount"
    /// Default share of an income to give, in percent.
    static let defaultGivePercentKey = "defaultGivePercent"
    static let defaultGivePercent: Double = 10
    /// The account used for the last expense / income, so the next one starts there.
    static let lastExpenseAccountKey = "lastExpenseAccountID"
    static let lastIncomeAccountKey = "lastIncomeAccountID"
    /// The This month gauge counts giving (set-aside shares and gifts); off leaves it out.
    static let homeIncludesGivingKey = "homeIncludesGiving"

    static var givePercent: Double {
        UserDefaults.standard.object(forKey: defaultGivePercentKey) as? Double ?? defaultGivePercent
    }

    /// Used for new incomes; the ones already saved keep their share.
    static func setGivePercent(_ percent: Double) {
        UserDefaults.standard.set(min(max(percent, 0), 100), forKey: defaultGivePercentKey)
    }

    /// Income categories that new incomes give nothing from. Only the exceptions are kept, so any other category gives.
    static let nonGivingIncomeKey = "nonGivingIncomeCategories"

    /// Whether incomes in the category start with the usual share to give. Inside a category that doesn't, none do.
    static func givesFromIncome(_ category: MoneyCategory) -> Bool {
        !isMarkedAsNonGiving(category) && !(category.parent.map(isMarkedAsNonGiving) ?? false)
    }

    static func isMarkedAsNonGiving(_ category: MoneyCategory) -> Bool {
        UserDefaults.standard.stringArray(forKey: nonGivingIncomeKey)?.contains(category.id.uuidString) ?? false
    }

    static func markAsNonGiving(_ category: MoneyCategory, _ isNonGiving: Bool) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: nonGivingIncomeKey) ?? [])
        if isNonGiving { ids.insert(category.id.uuidString) } else { ids.remove(category.id.uuidString) }
        UserDefaults.standard.set(ids.sorted(), forKey: nonGivingIncomeKey)
    }

    /// The share a new income starts with: 0 when none of its categories give, else the usual one.
    static func givePercent(for categories: [MoneyCategory]) -> Double {
        categories.isEmpty || categories.contains(where: givesFromIncome) ? givePercent : 0
    }

    static func lastAccountKey(for kind: CategoryKind) -> String {
        kind == .income ? lastIncomeAccountKey : lastExpenseAccountKey
    }

    static func lastAccountID(for kind: CategoryKind) -> UUID? {
        UserDefaults.standard.string(forKey: lastAccountKey(for: kind)).flatMap(UUID.init)
    }

    static func rememberAccount(_ account: Account, for kind: CategoryKind) {
        UserDefaults.standard.set(account.id.uuidString, forKey: lastAccountKey(for: kind))
    }

    /// The date of the last transaction you added, so the next one starts there. Paid bills don't count.
    static let lastTransactionDateKey = "lastTransactionDate"

    /// The date a new transaction starts with: the last one's day, at the time it is now. Today the first time.
    static var startDate: Date {
        guard let last = UserDefaults.standard.object(forKey: lastTransactionDateKey) as? Date else { return .now }
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute, .second], from: .now)
        return calendar.date(byAdding: time, to: calendar.startOfDay(for: last)) ?? last
    }

    static func rememberDate(_ date: Date) {
        UserDefaults.standard.set(date, forKey: lastTransactionDateKey)
    }
}
