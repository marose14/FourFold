import SwiftUI
import SwiftData
import Charts

// Insights: the big picture. Every year's income and expenses side by side, then a closer look
// at one year (what was left, how much of the income was kept, an average month, where the money
// went compared with the year before, the biggest expenses), and what you own minus what you owe
// over time. Opened from the home ☰ menu. Follows the Include giving switch, like the home pages.

// MARK: - Calculations

/// One year's income and expenses.
struct YearTotals: Identifiable {
    let year: Int
    let income: Int
    let expenses: Int
    var id: Int { year }
    var leftOver: Int { income - expenses }
    /// Share of the income kept (not spent), or nil with no income.
    var savingsRate: Double? { income > 0 ? Double(leftOver) / Double(income) : nil }
}

/// A month's net worth: all accounts counted in the total, at the end of the month.
struct NetWorthPoint: Identifiable {
    let monthStart: Date
    let amount: Int
    var id: Date { monthStart }
}

enum Insights {
    private static var calendar: Calendar { Calendar.current }

    static func yearInterval(_ year: Int) -> DateInterval {
        let start = calendar.date(from: DateComponents(year: year)) ?? .now
        return Stats.year(containing: start)
    }

    /// Every year from the first transaction to this year, oldest first.
    static func years(_ transactions: [MoneyTransaction], now: Date = .now) -> [Int] {
        let thisYear = calendar.component(.year, from: now)
        let first = transactions.map(\.date).min().map { calendar.component(.year, from: $0) } ?? thisYear
        return Array(min(first, thisYear)...thisYear)
    }

    static func yearTotals(_ transactions: [MoneyTransaction], years: [Int], includeGiving: Bool) -> [YearTotals] {
        years.map { year in
            let t = Stats.totals(transactions, in: yearInterval(year), includeGiving: includeGiving)
            return YearTotals(year: year, income: t.income, expenses: t.expenses)
        }
    }

    // An expense "repeats" (rent, a subscription, a loan payment) when it is a recurring bill payment,
    // or about the same amount (within 10 %) with the same title in the same category in 3 or more
    // different months of the year. Flights from "Airline" at different prices do not.
    // Worked out in `InsightsSnapshot.make`.

    /// The categories left out of "Biggest one-off expenses", stored as "uuid,uuid".
    static let excludedKey = "insightsOneOffExcludedCategories"
    /// Whether that list leaves out expenses that come back every month.
    static let hidesRepeatingKey = "insightsOneOffHidesRepeating"

    static func ids(from raw: String) -> Set<UUID> {
        Set(raw.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }


    /// Months with data in the year so far: 12 for past years, up to this month for this year.
    static func monthsCounted(in year: Int, now: Date = .now) -> Int {
        let thisYear = calendar.component(.year, from: now)
        if year < thisYear { return 12 }
        if year > thisYear { return 0 }
        return calendar.component(.month, from: now)
    }

    /// Net worth at the end of each month, from the first month with any account or transaction:
    /// the counted accounts' opening balances plus every change to them (`flows`).
    static func netWorth(opening: Int, firstDate openingDate: Date?, flows unsorted: [(date: Date, amount: Int)],
                         now: Date = .now) -> [NetWorthPoint] {
        let flows = unsorted.sorted { $0.date < $1.date }
        let firstDate = ([openingDate].compactMap { $0 } + flows.map(\.date)).min() ?? now
        guard var month = calendar.dateInterval(of: .month, for: firstDate)?.start,
              let end = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        var points: [NetWorthPoint] = []
        var running = opening
        var index = 0
        var guardCount = 0
        while month <= end, guardCount < 1200 {
            guardCount += 1
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            while index < flows.count, flows[index].date < next {
                running += flows[index].amount
                index += 1
            }
            points.append(NetWorthPoint(monthStart: month, amount: running))
            month = next
        }
        return points
    }
}

// MARK: - Snapshot

/// A plain copy of what the Insights page needs, made once when the data changes. Reading the
/// database (each transaction's account, categories and splits) is the slow part, so it is done
/// once here; everything on the page is then worked out from these simple values, which is quick
/// enough to redo on every tap ("Show 5 more", a category in the gear, another year).
struct InsightsSnapshot {
    struct Part {
        let categoryID: UUID?
        let parentID: UUID?
        let rootID: UUID?
        let amount: Int
        let isGiving: Bool
    }

    struct Row {
        let id: UUID
        let date: Date
        let year: Int
        let month: Int
        let amount: Int
        let kind: TransactionKind
        let parts: [Part]
        /// Incomes: the share set aside for giving.
        let setAside: Int
        /// Expenses: the part in giving categories.
        var givingPart: Int { parts.filter(\.isGiving).reduce(0) { $0 + $1.amount } }
    }

    struct CategoryInfo {
        let name: String
        let colorHex: String
        let hasChildren: Bool
    }

    let rows: [Row]
    let years: [Int]
    let categories: [UUID: CategoryInfo]
    let netWorth: [NetWorthPoint]
    let netWorthCurrency: String
    /// Not in the net worth, because of their currency.
    let leftOut: [Account]
    /// Expenses that come back every month (see `Insights.isRepeating`).
    let repeating: Set<UUID>
    /// The real transactions, to show and open the few that are listed.
    let byID: [UUID: MoneyTransaction]
    /// Per year: money moved into mortgage and loan accounts (minus any taken back out).
    let paidDown: [Int: Int]
    /// Per year: money moved into investment accounts (minus any taken back out).
    let invested: [Int: Int]

    @MainActor
    static func make(transactions: [MoneyTransaction], accounts: [Account], categories: [MoneyCategory],
                     mortgageAccountIDs: Set<UUID> = [], now: Date = .now) -> InsightsSnapshot {
        let calendar = Calendar.current
        var rows: [Row] = []
        var titles: [UUID: String] = [:]
        var singleCategory: [UUID: UUID?] = [:]
        var bills = Set<UUID>()
        let inNetWorth = Account.counted(accounts)
        let counted = Set(inNetWorth.accounts.map(\.id))
        // Archived accounts count in the past, so that archiving one doesn't change earlier months.
        var archived: [UUID: (last: Date, left: Int)] = [:]
        for a in inNetWorth.accounts where a.isArchived { archived[a.id] = (a.openingDate, a.openingBalanceMinor) }
        let thisMonth = calendar.dateInterval(of: .month, for: now)
        var flows: [(date: Date, amount: Int)] = []
        // Where the money left over went: loans (mortgage groups and loan accounts) and investments.
        let loans = mortgageAccountIDs.union(accounts.filter { $0.type == .loan }.map(\.id))
        let investments = Set(accounts.filter { $0.type == .investment }.map(\.id))
        var paidDown: [Int: Int] = [:]
        var invested: [Int: Int] = [:]
        rows.reserveCapacity(transactions.count)

        for t in transactions {
            let comps = calendar.dateComponents([.year, .month], from: t.date)
            let parts = t.kind == .expense ? t.categoryParts.map { part in
                Part(categoryID: part.category?.id, parentID: part.category?.parent?.id,
                     rootID: part.category?.root.id, amount: part.amountMinor,
                     isGiving: Giving.isGiving(part.category))
            } : []
            let setAside = t.kind == .income ? Giving.share(of: t.amountMinor, percent: t.givePercent) : 0
            rows.append(Row(id: t.id, date: t.date, year: comps.year ?? 0, month: comps.month ?? 0,
                            amount: t.amountMinor, kind: t.kind, parts: parts, setAside: setAside))
            if t.kind == .expense {
                titles[t.id] = t.displayTitle.lowercased()
                singleCategory[t.id] = t.category?.id
                if t.billID != nil { bills.insert(t.id) }
            }
            // Net worth: money into or out of the accounts counted in the total.
            var flow = 0
            func count(_ amount: Int, in account: Account?) {
                guard let id = account?.id, counted.contains(id) else { return }
                flow += amount
                if let known = archived[id], let end = thisMonth?.end, t.date < end {
                    archived[id] = (max(known.last, t.date), known.left + amount)
                }
            }
            count(t.kind == .income ? t.amountMinor : -t.amountMinor, in: t.account)
            if t.kind == .transfer { count(t.amountMinor, in: t.toAccount) }
            if flow != 0 { flows.append((t.date, flow)) }
            // Transfers between a loan or investment account and the rest; moves inside the group don't count.
            if t.kind == .transfer, let from = t.account?.id, let to = t.toAccount?.id, let year = comps.year {
                for (group, into) in [(loans, true), (investments, false)] where group.contains(from) != group.contains(to) {
                    let amount = group.contains(to) ? t.amountMinor : -t.amountMinor
                    if into { paidDown[year, default: 0] += amount } else { invested[year, default: 0] += amount }
                }
            }
        }

        // Repeating expenses: grouped by year, title and category first, so each one is only
        // compared with the few that look like it (not with every other expense).
        var groups: [String: [Row]] = [:]
        for row in rows where row.kind == .expense {
            let key = "\(row.year)|\(titles[row.id] ?? "")|\(singleCategory[row.id].flatMap { $0?.uuidString } ?? "")"
            groups[key, default: []].append(row)
        }
        var repeating = bills
        for group in groups.values where group.count >= 3 {
            for row in group {
                let tolerance = abs(Double(row.amount)) * 0.1
                let months = Set(group.filter { abs(Double($0.amount - row.amount)) <= tolerance }.map(\.month))
                if months.count >= 3 { repeating.insert(row.id) }
            }
        }

        var infos: [UUID: CategoryInfo] = [:]
        for c in categories {
            infos[c.id] = CategoryInfo(name: c.name, colorHex: c.colorHex,
                                       hasChildren: categories.contains { $0.parent?.id == c.id })
        }

        let thisYear = calendar.component(.year, from: now)
        let firstYear = rows.map(\.year).min() ?? thisYear
        // What was still in an archived account leaves the month after it was last used (this month at the latest),
        // so that the net worth now is the total on the Accounts page.
        for (last, left) in archived.values where left != 0 {
            guard let thisMonth, let after = calendar.dateInterval(of: .month, for: last)?.end else { continue }
            flows.append((min(after, thisMonth.start), -left))
        }
        let netWorth = Insights.netWorth(opening: inNetWorth.accounts.reduce(0) { $0 + $1.openingBalanceMinor },
                                         firstDate: inNetWorth.accounts.map(\.openingDate).min(),
                                         flows: flows, now: now)

        return InsightsSnapshot(rows: rows, years: Array(min(firstYear, thisYear)...thisYear), categories: infos,
                                netWorth: counted.isEmpty ? [] : netWorth, netWorthCurrency: inNetWorth.currency,
                                leftOut: inNetWorth.leftOut.filter { !$0.isArchived }, repeating: repeating,
                                byID: Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
                                paidDown: paidDown, invested: invested)
    }

    func yearTotals(includeGiving: Bool) -> [YearTotals] {
        var income: [Int: Int] = [:]
        var expenses: [Int: Int] = [:]
        for row in rows {
            switch row.kind {
            case .income: income[row.year, default: 0] += row.amount - (includeGiving ? 0 : row.setAside)
            case .expense: expenses[row.year, default: 0] += row.amount - (includeGiving ? 0 : row.givingPart)
            case .transfer: break
            }
        }
        return years.map { YearTotals(year: $0, income: income[$0] ?? 0, expenses: expenses[$0] ?? 0) }
    }

    /// The year's expenses by top-level category, largest first (like `Stats.expensesByCategory`).
    func slices(in year: Int, includeGiving: Bool) -> [CategorySlice] {
        var sums: [String: (root: UUID?, amount: Int)] = [:]
        for row in rows where row.kind == .expense && row.year == year {
            for part in row.parts where includeGiving || !part.isGiving {
                let key = part.rootID?.uuidString ?? "uncategorized"
                sums[key, default: (part.rootID, 0)].amount += part.amount
            }
        }
        return sums.map { key, value in
            if let root = value.root, let info = categories[root] {
                return CategorySlice(id: key, name: info.name, colorHex: info.colorHex, amountMinor: value.amount,
                                     categoryID: root, hasChildren: info.hasChildren)
            }
            return CategorySlice(id: key, name: L("Uncategorized"), colorHex: "BFBFBF", amountMinor: value.amount)
        }
        .sorted { ($0.amountMinor, $1.name) > ($1.amountMinor, $0.name) }
    }

    /// Every category with an expense in any year. A top-level one counts its sub-categories' expenses too.
    var categoriesWithExpenses: Set<UUID> {
        Set(rows.flatMap(\.parts).flatMap { [$0.categoryID, $0.parentID].compactMap { $0 } })
    }

    /// The year's expenses for "Biggest one-off expenses", largest first.
    func biggest(in year: Int, includeGiving: Bool, excluded: Set<UUID>, hidesRepeating: Bool) -> [Row] {
        rows.filter { row in
            guard row.kind == .expense, row.amount > 0, row.year == year else { return false }
            if !includeGiving, !row.parts.isEmpty, row.parts.allSatisfy(\.isGiving) { return false }
            if hidesRepeating, repeating.contains(row.id) { return false }
            if !excluded.isEmpty, !row.parts.isEmpty, row.parts.allSatisfy({ part in
                part.categoryID.map { excluded.contains($0) } == true || part.parentID.map { excluded.contains($0) } == true
            }) { return false }
            return true
        }
        .sorted { $0.amount > $1.amount }
    }
}

// MARK: - Page

struct InsightsView: View {
    @Query(sort: \MoneyTransaction.date) private var transactions: [MoneyTransaction]
    @Query private var accounts: [Account]
    @Query private var mortgages: [MortgageGroup]
    @AppStorage(Preferences.homeIncludesGivingKey) private var includeGiving = true

    /// "Biggest one-off expenses": left-out categories and whether repeating expenses are hidden.
    @AppStorage(Insights.excludedKey) private var excludedRaw = ""
    @AppStorage(Insights.hidesRepeatingKey) private var hidesRepeating = true

    /// The year looked at more closely.
    @State private var selectedYear = Calendar.current.component(.year, from: .now)
    @State private var editing: MoneyTransaction?
    @State private var showingOneOffSettings = false
    /// How many of the biggest one-off expenses are shown; "Show 5 more" adds five.
    @State private var oneOffLimit = 5

    @Query private var allCategories: [MoneyCategory]
    /// Everything worked out from the data, made once (see `InsightsSnapshot`); nil while loading.
    @State private var snapshot: InsightsSnapshot?

    private static var income: String { TransactionKind.income.pluralTitle }
    private static var expenses: String { L("Expenses") }

    /// Changes whenever a transaction, account or category is added, changed or removed,
    /// so the snapshot is made again.
    private var dataVersion: Int {
        var hasher = Hasher()
        hasher.combine(transactions.count)
        hasher.combine(accounts.count)
        hasher.combine(allCategories.count)
        hasher.combine(LanguageSetting.shared.current)   // the snapshot has some text in it
        for t in transactions { hasher.combine(t.updatedAt) }
        for a in accounts { hasher.combine(a.includeInTotals); hasher.combine(a.isArchived); hasher.combine(a.openingBalanceMinor); hasher.combine(a.typeRaw)
            hasher.combine(a.currencyCode); hasher.combine(a.openingDate) }
        for m in mortgages { hasher.combine(m.accountID) }
        return hasher.finalize()
    }

    var body: some View {
        Group {
            if let snapshot {
                content(snapshot)
            } else {
                // First time: a spinner while the data is read.
                VStack(spacing: Spacing.s) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(Theme.slate)
                    Text("Reading your data…")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: dataVersion) {
            // Let the page slide in (and the spinner show) before reading the data.
            if snapshot == nil { try? await Task.sleep(for: .milliseconds(250)) }
            snapshot = InsightsSnapshot.make(transactions: transactions, accounts: accounts, categories: allCategories,
                                             mortgageAccountIDs: Set(mortgages.compactMap(\.accountID)))
        }
    }

    private func content(_ snapshot: InsightsSnapshot) -> some View {
        let years = snapshot.years
        let totals = snapshot.yearTotals(includeGiving: includeGiving)
        let year = totals.first { $0.year == selectedYear } ?? totals.last
        let previous = totals.first { $0.year == selectedYear - 1 }

        return ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if !includeGiving {
                    Label("Without giving", systemImage: "heart.slash")
                        .font(AppFont.caption)
                        .tracking(Tracking.caps)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                        .frame(maxWidth: .infinity)
                }

                card(title: L("Every year")) {
                    VStack(spacing: Spacing.s) {
                        yearsChart(totals)
                        legend
                        yearsTable(totals)
                    }
                }

                if let year {
                    yearPicker(years)
                    yearSummary(year, previous: previous,
                                paidDown: snapshot.paidDown[year.year] ?? 0, invested: snapshot.invested[year.year] ?? 0)
                    averageMonth(year)
                    categories(for: year.year, snapshot: snapshot)
                    biggestExpenses(in: year.year, snapshot: snapshot)
                }

                netWorthCard(snapshot)
            }
            .foregroundStyle(Theme.ink)
            .padding(Spacing.screen)
        }
        .opensTransaction($editing)
        .sheet(isPresented: $showingOneOffSettings) {
            OneOffSettings(excludedRaw: $excludedRaw, hidesRepeating: $hidesRepeating,
                           withExpenses: snapshot.categoriesWithExpenses)
        }
        // A different list starts again with five.
        .onChange(of: selectedYear) { oneOffLimit = 5 }
        .onChange(of: excludedRaw) { oneOffLimit = 5 }
        .onChange(of: hidesRepeating) { oneOffLimit = 5 }
    }

    // MARK: Every year

    /// Income and expenses side by side for each year.
    private func yearsChart(_ totals: [YearTotals]) -> some View {
        Chart {
            ForEach(totals) { year in
                BarMark(x: .value("Year", String(year.year)),
                        y: .value("Amount", Double(year.income) / 100))
                    .foregroundStyle(by: .value("Type", Self.income))
                    .position(by: .value("Type", Self.income))
                    .cornerRadius(4)
                BarMark(x: .value("Year", String(year.year)),
                        y: .value("Amount", Double(year.expenses) / 100))
                    .foregroundStyle(by: .value("Type", Self.expenses))
                    .position(by: .value("Type", Self.expenses))
                    .cornerRadius(4)
            }
        }
        .chartForegroundStyleScale([Self.income: Theme.incomeChart, Self.expenses: Theme.expenseChart])
        .chartLegend(.hidden)
        .chartYAxis { amountAxis }
        .frame(height: 200)
        .accessibilityLabel(totals.map { L("\(String($0.year)): income \(Money.format($0.income)), expenses \(Money.format($0.expenses))") }
            .joined(separator: ". "))
    }

    private var legend: some View {
        HStack(spacing: 20) {
            LegendItem(color: Theme.incomeChart, text: Self.income)
            LegendItem(color: Theme.expenseChart, text: Self.expenses)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    /// YEAR · IN · OUT · LEFT, newest first. Tap a year to look at it below.
    private func yearsTable(_ totals: [YearTotals]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Year").frame(maxWidth: .infinity, alignment: .leading)
                Text("In").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Out").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Left").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(AppFont.caption)
            .tracking(Tracking.caps)
            .textCase(.uppercase)
            .foregroundStyle(Theme.ink.opacity(0.55))
            .padding(.vertical, 6)

            ForEach(totals.reversed()) { year in
                Divider()
                Button {
                    withAnimation { selectedYear = year.year }
                } label: {
                    HStack {
                        Text(String(year.year))
                            .fontWeight(year.year == selectedYear ? .semibold : .regular)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.plain(Double(year.income) / 100)).frame(maxWidth: .infinity, alignment: .trailing)
                        Text(Money.plain(Double(year.expenses) / 100)).frame(maxWidth: .infinity, alignment: .trailing)
                        Text(Money.plain(Double(year.leftOver) / 100))
                            .foregroundStyle(year.leftOver >= 0 ? Theme.okText : Theme.warningText)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.footnote.monospacedDigit())
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: One year

    private func yearPicker(_ years: [Int]) -> some View {
        HStack {
            Text(selectedYear == Calendar.current.component(.year, from: .now)
                 ? L("\(String(selectedYear)) so far") : String(selectedYear))
                .font(AppFont.sectionTitle)
                .tracking(Tracking.caps)
                .textCase(.uppercase)
            Spacer()
            Menu {
                Picker("Year", selection: $selectedYear) {
                    ForEach(years.reversed(), id: \.self) { Text(String($0)).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("Change year")
                    Image(systemName: "chevron.up.chevron.down")
                        .font(AppFont.icon(11, weight: .semibold))
                }
                .font(.subheadline)
                .foregroundStyle(Theme.slate)
            }
        }
        .padding(.top, Spacing.xs)
    }

    /// IN / OUT / LEFT for the year, the share of income kept, and how it compares with the year before.
    private func yearSummary(_ year: YearTotals, previous: YearTotals?, paidDown: Int, invested: Int) -> some View {
        VStack(spacing: Spacing.m) {
            VStack(spacing: 0) {
                HStack(spacing: Spacing.s) {
                    stat(L("In"), Money.format(year.income), tint: Theme.green)
                    stat(L("Out"), Money.format(year.expenses), tint: Theme.pink)
                    stat(L("Left"), Money.format(year.leftOver, showSign: true), tint: Theme.beige)
                }
                leftOverSplit(year.leftOver, paidDown: paidDown, invested: invested)
            }
            if let rate = year.savingsRate {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    ProgressView(value: min(max(rate, 0), 1))
                        .tint(Theme.incomeArc)
                    HStack {
                        Text("Kept \(rate.text(.percent.precision(.fractionLength(0)))) of the income")
                        Spacer()
                        if let previousRate = previous?.savingsRate {
                            Text("\(previousRate.text(.percent.precision(.fractionLength(0)))) in \(String(year.year - 1))")
                                .foregroundStyle(Theme.ink.opacity(0.5))
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                }
            }
        }
    }

    /// Under LEFT: where what was left went. A beige panel joined to the LEFT box by a tab, split in
    /// three: paid down on loans, put into investments, and the rest.
    private func leftOverSplit(_ leftOver: Int, paidDown: Int, invested: Int) -> some View {
        let rest = leftOver - paidDown - invested
        return VStack(spacing: 0) {
            // The tab: as wide as the LEFT box, under it, so the panel hangs from it.
            GeometryReader { proxy in
                let boxWidth = (proxy.size.width - Spacing.s * 2) / 3
                Rectangle()
                    .fill(Theme.beige)
                    .frame(width: boxWidth * 0.5)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, boxWidth * 0.25)
            }
            .frame(height: Spacing.xs)
            HStack(spacing: Spacing.xs) {
                splitPart(L("Loans"), paidDown, symbol: "percent")
                splitPart(L("Stocks"), invested, symbol: "chart.line.uptrend.xyaxis")
                splitPart(L("Rest"), rest, symbol: "banknote", showSign: true)
            }
            .padding(Spacing.xs)
            .background(Theme.beige, in: RoundedRectangle(cornerRadius: Radius.box - 6, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Of what was left: \(Money.format(paidDown)) paid down on loans, \(Money.format(invested)) put into investments, \(Money.format(rest, showSign: true)) left after that")
    }

    private func splitPart(_ label: String, _ amount: Int, symbol: String, showSign: Bool = false) -> some View {
        VStack(spacing: Spacing.xxs) {
            Label(label.uppercased(), systemImage: symbol)
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Theme.ink.opacity(0.7))
            Text(Money.format(amount, showSign: showSign))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(amount < 0 ? Theme.warningText : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.s)
        .padding(.horizontal, Spacing.xxs)
        .background(.white.opacity(0.55), in: RoundedRectangle(cornerRadius: Radius.box - 10, style: .continuous))
    }

    /// Income and expenses in an average month of the year (this year: the months so far).
    private func averageMonth(_ year: YearTotals) -> some View {
        let months = max(Insights.monthsCounted(in: year.year), 1)
        return card(title: L("An average month")) {
            VStack(spacing: Spacing.xs) {
                averageRow(L("In"), year.income / months, color: Theme.okText)
                averageRow(L("Out"), year.expenses / months, color: Theme.ink)
                Divider()
                averageRow(L("Left"), year.leftOver / months, color: year.leftOver >= 0 ? Theme.okText : Theme.warningText,
                           showSign: true)
                Text(months == 12 ? "The year divided by 12." : "Over the \(months) months so far.")
                    .font(.caption)
                    .foregroundStyle(Theme.ink.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func averageRow(_ label: String, _ amount: Int, color: Color, showSign: Bool = false) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(Money.format(amount, showSign: showSign))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .font(.subheadline)
    }

    /// Where the money went in the year, largest first, with the change from the year before.
    private func categories(for year: Int, snapshot: InsightsSnapshot) -> some View {
        let slices = snapshot.slices(in: year, includeGiving: includeGiving)
        let before = snapshot.slices(in: year - 1, includeGiving: includeGiving)
        // The bars compare what was spent; a category with more money back than spent has no share.
        let total = max(slices.reduce(0) { $0 + max($1.amountMinor, 0) }, 1)
        // Compare only when the year before has anything to compare with.
        let compares = !before.isEmpty
        return card(title: L("Where the money went")) {
            VStack(spacing: Spacing.s) {
                if slices.isEmpty {
                    Text("No expenses this year.")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(slices) { slice in
                    let share = Double(slice.amountMinor) / Double(total)
                    let last = before.first { $0.id == slice.id }?.amountMinor
                    let row = VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: slice.colorHex)).frame(width: 10, height: 10)
                            Text(slice.name).lineLimit(1)
                            Spacer()
                            if compares {
                                change(now: slice.amountMinor, before: last)
                            }
                            Text(Money.format(slice.amountMinor))
                                .monospacedDigit()
                                .frame(minWidth: 90, alignment: .trailing)
                            Image(systemName: "chevron.right")
                                .font(AppFont.icon(11, weight: .semibold))
                                .foregroundStyle(Theme.ink.opacity(slice.categoryID == nil ? 0 : 0.3))
                        }
                        .font(.subheadline)
                        GeometryReader { geo in
                            Capsule()
                                .fill(Color(hex: slice.colorHex))
                                .frame(width: max(geo.size.width * share, 4))
                        }
                        .frame(height: 5)
                    }
                    .contentShape(Rectangle())
                    // Tap a category to see how its spending changes over time.
                    if let id = slice.categoryID {
                        NavigationLink {
                            CategoryTrendView(categoryID: id)
                        } label: {
                            row
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows how this category's spending changes over time")
                    } else {
                        row
                    }
                }
                if !slices.isEmpty {
                    Text(compares ? "Arrows: compared with \(String(year - 1)), the whole year. Tap a category to see its trend."
                                  : "Tap a category to see its trend.")
                        .font(.caption)
                        .foregroundStyle(Theme.ink.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// "▲ 12 %" (spent more, in red) or "▼ 8 %" (spent less, in green); "new" when nothing the year before.
    @ViewBuilder
    private func change(now: Int, before: Int?) -> some View {
        if let before, before > 0 {
            let ratio = Double(now - before) / Double(before)
            if abs(ratio) >= 0.005 {
                Text("\(ratio > 0 ? "▲" : "▼") \(abs(ratio).text(.percent.precision(.fractionLength(0))))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(ratio > 0 ? Theme.warningText : Theme.okText)
            }
        } else if (before ?? 0) == 0 {
            Text("new")
                .font(.caption)
                .foregroundStyle(Theme.ink.opacity(0.45))
        }
    }

    /// The five largest one-off expenses of the year; tap one to open it. Anything that comes back
    /// month after month (rent, subscriptions, bills) is left out, so the list shows the purchases
    /// that stand out. The gear chooses categories to leave out too.
    private func biggestExpenses(in year: Int, snapshot: InsightsSnapshot) -> some View {
        let excluded = Insights.ids(from: excludedRaw)
        let candidates = snapshot.biggest(in: year, includeGiving: includeGiving, excluded: excluded,
                                          hidesRepeating: hidesRepeating)
        let biggest = candidates.prefix(oneOffLimit).compactMap { snapshot.byID[$0.id] }
        let remaining = candidates.count - min(candidates.count, oneOffLimit)
        let hidden = excluded.count + (hidesRepeating ? 1 : 0)
        return card(title: hidesRepeating ? L("Biggest one-off expenses") : L("Biggest expenses"),
                    accessory: AnyView(
                        Button { showingOneOffSettings = true } label: {
                            Image(systemName: hidden > 0 ? "gearshape.fill" : "gearshape")
                                .font(AppFont.icon(16, weight: .regular))
                                .foregroundStyle(Theme.slate)
                                .frame(width: 32, height: 24, alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Choose what this list leaves out"))) {
            VStack(spacing: 0) {
                ForEach(Array(biggest.enumerated()), id: \.element.id) { index, t in
                    if index > 0 { Divider().padding(.leading, 44) }
                    Button { editing = t } label: {
                        TransactionRow(transaction: t)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
                if biggest.isEmpty {
                    Text("No expenses this year.")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if remaining > 0 || oneOffLimit > 5 {
                    HStack {
                        if oneOffLimit > 5 {
                            Button("Show fewer") {
                                withAnimation { oneOffLimit = 5 }
                            }
                        }
                        Spacer()
                        if remaining > 0 {
                            Button("Show \(min(5, remaining)) more") {
                                withAnimation { oneOffLimit += 5 }
                            }
                            .fontWeight(.medium)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.slate)
                    .padding(.top, Spacing.s)
                }
            }
        }
    }

    // MARK: Net worth

    /// What you own minus what you owe at the end of each month, all time.
    private func netWorthCard(_ snapshot: InsightsSnapshot) -> some View {
        let points = snapshot.netWorth
        let now = points.last?.amount ?? 0
        let yearAgo = points.count > 12 ? points[points.count - 13].amount : points.first?.amount
        return card(title: L("Net worth"), trailing: Money.format(now, currency: snapshot.netWorthCurrency)) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Chart(points) { point in
                    AreaMark(x: .value("Month", point.monthStart, unit: .month),
                             y: .value("Net worth", Double(point.amount) / 100))
                        .foregroundStyle(LinearGradient(colors: [Theme.slateLight.opacity(0.4), Theme.slateLight.opacity(0.05)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Month", point.monthStart, unit: .month),
                             y: .value("Net worth", Double(point.amount) / 100))
                        .foregroundStyle(Theme.slate)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                    RuleMark(y: .value("Zero", 0))
                        .foregroundStyle(Theme.ink.opacity(0.2))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: points.count > 15 ? .year : .month)) { value in
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(points.count > 15 ? date.text(.dateTime.year(.twoDigits))
                                                       : date.text(.dateTime.month(.narrow)))
                            }
                        }
                    }
                }
                .chartYAxis { amountAxis }
                .frame(height: 180)
                .accessibilityLabel("Net worth over time, now \(Money.format(now, currency: snapshot.netWorthCurrency))")

                if let yearAgo {
                    let change = now - yearAgo
                    Text("\(Money.format(change, currency: snapshot.netWorthCurrency, showSign: true)) in the last 12 months. Everything counted in the total on the Accounts page: what you own minus what you owe.")
                        .font(.caption)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                }
                if !snapshot.leftOut.isEmpty { OtherCurrencyNote(accounts: snapshot.leftOut) }
            }
        }
    }

    // MARK: Parts

    private func card<Content: View>(title: String, trailing: String? = nil, accessory: AnyView? = nil,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .center) {
                Text(title.uppercased())
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
                if let accessory { accessory }
            }
            content()
        }
        .padding(Spacing.m)
        .background(.white, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
    }

    private func stat(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(spacing: Spacing.xxs) {
            Text(label.uppercased())
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .foregroundStyle(Theme.ink.opacity(0.7))
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.s)
        .padding(.horizontal, Spacing.xs)
        .background(tint, in: RoundedRectangle(cornerRadius: Radius.box - 6, style: .continuous))
    }

    private var amountAxis: some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
            AxisGridLine()
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(Money.plain(number))
                }
            }
        }
    }
}

// MARK: - What "Biggest one-off expenses" leaves out

/// The gear on "Biggest one-off expenses": hide repeating expenses or not, and categories to leave out.
struct OneOffSettings: View {
    @Binding var excludedRaw: String
    @Binding var hidesRepeating: Bool
    /// The categories that have expenses, so archived ones among them are listed too.
    let withExpenses: Set<UUID>

    @Environment(\.dismiss) private var dismiss
    @SortedCategories() private var categories: [MoneyCategory]

    /// Expense categories, each top-level one followed by its sub-categories. Archived ones only when
    /// they have expenses, since those can be among the biggest.
    private var expenseCategories: [MoneyCategory] {
        let usable = categories.filter { $0.kind == .expense && (!$0.isArchived || withExpenses.contains($0.id)) }
        return usable.filter { $0.parent == nil }.flatMap { parent in
            [parent] + usable.filter { $0.parent?.id == parent.id }
        }
    }

    private var excluded: Set<UUID> { Insights.ids(from: excludedRaw) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Hide repeating expenses", isOn: $hidesRepeating)
                        .tint(Theme.slate)
                } footer: {
                    Text("Leaves out recurring bills and anything that costs about the same every month, like rent or a subscription.")
                }

                Section {
                    ForEach(expenseCategories) { category in
                        let parentHidden = category.parent.map { excluded.contains($0.id) } ?? false
                        Button {
                            toggle(category)
                        } label: {
                            HStack(spacing: Spacing.s) {
                                SymbolBadge(symbol: category.symbol, colorHex: category.colorHex, size: 28)
                                Text(category.name)
                                    .foregroundStyle(Theme.ink.opacity(parentHidden ? 0.4 : 1))
                                Spacer()
                                // A filled circle: shown in the list; empty: left out.
                                Image(systemName: excluded.contains(category.id) || parentHidden
                                      ? "circle" : "checkmark.circle.fill")
                                    .font(AppFont.icon(20, weight: .regular))
                                    .foregroundStyle(excluded.contains(category.id) || parentHidden
                                                     ? Theme.ink.opacity(0.3) : Theme.slate)
                            }
                            .padding(.leading, category.parent == nil ? 0 : Spacing.l)
                        }
                        .disabled(parentHidden)
                    }
                } header: {
                    Text("Show these categories")
                } footer: {
                    Text("Tap a category to leave it out. Leaving out a category leaves out its sub-categories too.")
                }
            }
            .navigationTitle("Biggest expenses")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                if !excluded.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Show all") { excludedRaw = "" }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func toggle(_ category: MoneyCategory) {
        var ids = excluded
        if ids.contains(category.id) { ids.remove(category.id) } else { ids.insert(category.id) }
        excludedRaw = ids.map(\.uuidString).sorted().joined(separator: ",")
    }
}
