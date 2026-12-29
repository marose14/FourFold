import Foundation

struct MonthPoint: Identifiable {
    let monthStart: Date
    let income: Int
    let expenses: Int
    var id: Date { monthStart }
}

struct CategorySlice: Identifiable {
    let id: String
    let name: String
    let colorHex: String
    let amountMinor: Int
    /// The category behind the slice (nil for "Uncategorized" and "Other").
    var categoryID: UUID? = nil
    /// The category has sub-categories, so tapping its slice can show them.
    var hasChildren = false

    /// Expenses without a category.
    static func uncategorized(id: String, _ amountMinor: Int) -> CategorySlice {
        CategorySlice(id: id, name: L("Uncategorized"), colorHex: "BFBFBF", amountMinor: amountMinor)
    }

    /// The order of the slices: the largest first, and by name when they are the same.
    static func isLarger(_ a: CategorySlice, _ b: CategorySlice) -> Bool {
        (a.amountMinor, b.name) > (b.amountMinor, a.name)
    }
}

/// Calculations used by the home screen and budgets.
/// Transfers are never counted as income or expenses.
enum Stats {
    static var calendar: Calendar { Calendar.current }

    static func month(containing date: Date) -> DateInterval {
        calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 1)
    }

    static func year(containing date: Date) -> DateInterval {
        calendar.dateInterval(of: .year, for: date) ?? DateInterval(start: date, duration: 1)
    }

    static func isInside(_ date: Date, _ interval: DateInterval) -> Bool {
        date >= interval.start && date < interval.end
    }

    /// Income and expenses in the interval.
    /// - Parameter includeGiving: false leaves giving out on both sides: each income counts without
    ///   the share set aside for giving, and spending in giving categories doesn't count as an expense.
    static func totals(_ transactions: some Collection<MoneyTransaction>, in interval: DateInterval,
                       includeGiving: Bool = true) -> (income: Int, expenses: Int) {
        var income = 0
        var expenses = 0
        for t in transactions where isInside(t.date, interval) {
            // + the share set aside from an income, − the giving part of an expense.
            let giving = includeGiving ? 0 : Giving.change(by: t)
            switch t.kind {
            case .income: income += t.amountMinor - giving
            case .expense: expenses += t.spentMinor + giving
            case .transfer: break
            }
        }
        return (income, expenses)
    }

    /// The transactions inside `interval`, found by binary search.
    /// - Parameter sorted: must be sorted by date, oldest first (as the home screen's query is).
    static func within(_ sorted: [MoneyTransaction], _ interval: DateInterval) -> ArraySlice<MoneyTransaction> {
        func firstIndex(notBefore date: Date) -> Int {
            var low = 0, high = sorted.count
            while low < high {
                let mid = (low + high) / 2
                if sorted[mid].date < date { low = mid + 1 } else { high = mid }
            }
            return low
        }
        let start = firstIndex(notBefore: interval.start)
        let end = max(firstIndex(notBefore: interval.end), start)
        return sorted[start..<end]
    }

    /// Income and expenses for each of the last `count` months, oldest first.
    /// - Parameter sorted: must be sorted by date, oldest first; only each month's own transactions are read.
    static func lastMonths(_ count: Int, sorted transactions: [MoneyTransaction], now: Date = .now,
                           includeGiving: Bool = true) -> [MonthPoint] {
        let currentStart = month(containing: now).start
        var points: [MonthPoint] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            guard let start = calendar.date(byAdding: .month, value: -offset, to: currentStart) else { continue }
            let interval = month(containing: start)
            let t = totals(within(transactions, interval), in: interval, includeGiving: includeGiving)
            points.append(MonthPoint(monthStart: start, income: t.income, expenses: t.expenses))
        }
        return points
    }

    /// The first day of each month in a year, January first.
    static func monthStarts(inYear year: Int) -> [Date] {
        (1...12).compactMap { calendar.date(from: DateComponents(year: year, month: $0)) }
    }

    /// Income and expenses for each month of a year, January first. Months that haven't started yet are left out.
    /// - Parameter sorted: must be sorted by date, oldest first.
    static func months(ofYear year: Int, sorted transactions: [MoneyTransaction], now: Date = .now,
                       includeGiving: Bool = true) -> [MonthPoint] {
        monthStarts(inYear: year).filter { $0 <= now }.map { start in
            let interval = month(containing: start)
            let t = totals(within(transactions, interval), in: interval, includeGiving: includeGiving)
            return MonthPoint(monthStart: start, income: t.income, expenses: t.expenses)
        }
    }

    /// Expenses in the interval grouped by top-level category, largest first.
    /// A split transaction counts each part in its own category.
    /// - Parameter includeGiving: false leaves out giving categories (see `Giving.isGiving`).
    static func expensesByCategory(_ transactions: some Collection<MoneyTransaction>, in interval: DateInterval,
                                   includeGiving: Bool = true) -> [CategorySlice] {
        var sums: [String: CategorySlice] = [:]
        for t in transactions where t.kind == .expense && isInside(t.date, interval) {
            for part in t.categoryParts where part.amountMinor != 0 && (includeGiving || !Giving.isGiving(part.category)) {
                let key = part.category?.root.id.uuidString ?? "uncategorized"
                let amount = (sums[key]?.amountMinor ?? 0) + part.amountMinor
                if let root = part.category?.root {
                    sums[key] = CategorySlice(id: key, name: root.name, colorHex: root.colorHex, amountMinor: amount,
                                              categoryID: root.id, hasChildren: !(root.children ?? []).isEmpty)
                } else {
                    sums[key] = .uncategorized(id: key, amount)
                }
            }
        }
        return sums.values.sorted(by: CategorySlice.isLarger)
    }

    /// Expenses in the interval inside one top-level category, grouped by sub-category, largest first.
    /// Expenses put on the top-level category itself become "Other".
    /// Sub-categories usually share their parent's colour, so the slices get lighter and darker shades of it.
    static func expensesBySubcategory(of parent: CategorySlice,
                                      _ transactions: some Collection<MoneyTransaction>,
                                      in interval: DateInterval,
                                      includeGiving: Bool = true) -> [CategorySlice] {
        guard let parentID = parent.categoryID else { return [] }
        var sums: [String: (name: String, id: UUID?, amount: Int)] = [:]
        for t in transactions where t.kind == .expense && isInside(t.date, interval) {
            for part in t.categoryParts where part.amountMinor != 0 && (includeGiving || !Giving.isGiving(part.category)) {
                guard let category = part.category, category.root.id == parentID else { continue }
                let isParent = category.parent == nil
                let key = isParent ? "other" : category.id.uuidString
                sums[key, default: (isParent ? L("Other") : category.name, isParent ? nil : category.id, 0)].amount
                    += part.amountMinor
            }
        }
        return sums
            .sorted { ($0.value.amount, $1.value.name) > ($1.value.amount, $0.value.name) }
            .enumerated()
            .map { index, entry in
                CategorySlice(id: entry.key, name: entry.value.name,
                              colorHex: shade(of: parent.colorHex, index),
                              amountMinor: entry.value.amount, categoryID: entry.value.id)
            }
    }

    /// The colour itself first, then alternately lighter and darker versions of it.
    static func shade(of hex: String, _ index: Int) -> String {
        let steps: [Double] = [0, 0.45, -0.3, 0.7, -0.5, 0.25, -0.15, 0.85]
        let step = steps[index % steps.count]
        let base = RGB(hex: hex)
        let target = step >= 0 ? RGB(r: 1, g: 1, b: 1) : RGB(r: 0, g: 0, b: 0)
        return base.mixed(with: target, amount: abs(step)).hex
    }

    static func interval(for budget: Budget, now: Date = .now) -> DateInterval {
        budget.period == .monthly ? month(containing: now) : year(containing: now)
    }

    /// How much has been spent in the budget's category (and its sub-categories) this period.
    static func spent(on budget: Budget, _ transactions: [MoneyTransaction], now: Date = .now) -> Int {
        guard let category = budget.category else { return 0 }
        return spent(in: category, transactions, during: interval(for: budget, now: now))
    }

    /// Expenses in a category and its sub-categories during `range`. Only the matching parts of split transactions count.
    static func spent(in category: MoneyCategory, _ transactions: [MoneyTransaction], during range: DateInterval) -> Int {
        var total = 0
        for t in transactions where t.kind == .expense && isInside(t.date, range) {
            for part in t.categoryParts {
                guard let c = part.category else { continue }
                if c.id == category.id || c.parent?.id == category.id {
                    total += part.amountMinor
                }
            }
        }
        return total
    }

    // MARK: Accounts screen

    /// Spent in the budget's category (and its sub-categories) since 1 January.
    static func spentThisYear(on budget: Budget, _ transactions: [MoneyTransaction], now: Date = .now) -> Int {
        guard let category = budget.category else { return 0 }
        return spent(in: category, transactions, during: year(containing: now))
    }

    /// What you plan to spend in a month: all budgets that aren't archived, yearly ones as a twelfth.
    /// A budget inside another budget's category (e.g. Groceries under a Food budget) is left out,
    /// since the bigger budget already covers it. 0 when there are no budgets.
    static func monthlyBudget(_ budgets: [Budget]) -> Int {
        let active = budgets.filter { !$0.isArchived && $0.category != nil }
        let budgeted = Set(active.compactMap { $0.category?.id })
        var total = 0
        for budget in active {
            var ancestor = budget.category?.parent
            var covered = false
            while let parent = ancestor {
                if budgeted.contains(parent.id) { covered = true; break }
                ancestor = parent.parent
            }
            if covered { continue }
            total += budget.period == .monthly ? budget.amountMinor : budget.amountMinor / 12
        }
        return total
    }

    /// The budget amount for a whole year (a monthly budget × 12).
    static func yearlyAmount(of budget: Budget) -> Int {
        budget.period == .monthly ? budget.amountMinor * 12 : budget.amountMinor
    }
}
