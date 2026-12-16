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

    /// True for an expense that comes back: a recurring bill payment, or about the same amount
    /// (within 10 %) with the same title in the same category in 3 or more different months
    /// (rent, a subscription, a loan payment). Flights from "Airline" at different prices are not.
    static func isRepeating(_ t: MoneyTransaction, among expenses: [MoneyTransaction]) -> Bool {
        if t.billID != nil { return true }
        let title = t.displayTitle.lowercased()
        let tolerance = Double(t.amountMinor) * 0.1
        let months = Set(expenses.filter {
            $0.displayTitle.lowercased() == title
                && $0.category?.id == t.category?.id
                && abs(Double($0.amountMinor - t.amountMinor)) <= tolerance
        }
        .map { calendar.component(.month, from: $0.date) })
        return months.count >= 3
    }

    /// The categories left out of "Biggest one-off expenses", stored as "uuid,uuid".
    static let excludedKey = "insightsOneOffExcludedCategories"
    /// Whether that list leaves out expenses that come back every month.
    static let hidesRepeatingKey = "insightsOneOffHidesRepeating"

    static func ids(from raw: String) -> Set<UUID> {
        Set(raw.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }

    /// True when the whole expense is in left-out categories (or their sub-categories).
    static func isExcluded(_ t: MoneyTransaction, excluded: Set<UUID>) -> Bool {
        guard !excluded.isEmpty else { return false }
        return t.categoryParts.allSatisfy { part in
            guard let category = part.category else { return false }
            return excluded.contains(category.id) || category.parent.map { excluded.contains($0.id) } == true
        }
    }

    /// Months with data in the year so far: 12 for past years, up to this month for this year.
    static func monthsCounted(in year: Int, now: Date = .now) -> Int {
        let thisYear = calendar.component(.year, from: now)
        if year < thisYear { return 12 }
        if year > thisYear { return 0 }
        return calendar.component(.month, from: now)
    }

    /// Net worth at the end of each month, from the first month with any account or transaction.
    /// Uses the accounts counted in the total on the Accounts page.
    static func netWorth(accounts: [Account], transactions: [MoneyTransaction], now: Date = .now) -> [NetWorthPoint] {
        let counted = accounts.filter { $0.includeInTotals && !$0.isArchived }
        guard !counted.isEmpty else { return [] }
        let opening = counted.reduce(0) { $0 + $1.openingBalanceMinor }
        // Every change to a counted account, oldest first.
        let flows: [(date: Date, amount: Int)] = transactions.compactMap { t in
            let amount = counted.reduce(0) { $0 + Mortgages.flow(t, account: $1) }
            return amount == 0 ? nil : (t.date, amount)
        }
        .sorted { $0.date < $1.date }

        let firstDate = (counted.map(\.openingDate) + flows.map(\.date)).min() ?? now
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

// MARK: - Page

struct InsightsView: View {
    @Query(sort: \MoneyTransaction.date) private var transactions: [MoneyTransaction]
    @Query private var accounts: [Account]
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

    private static let income = "Income"
    private static let expenses = "Expenses"

    var body: some View {
        let years = Insights.years(transactions)
        let totals = Insights.yearTotals(transactions, years: years, includeGiving: includeGiving)
        let year = totals.first { $0.year == selectedYear } ?? totals.last
        let previous = totals.first { $0.year == selectedYear - 1 }

        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if !includeGiving {
                    Label("Without giving", systemImage: "heart.slash")
                        .font(AppFont.caption)
                        .tracking(Tracking.caps)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                        .frame(maxWidth: .infinity)
                }

                card(title: "Every year") {
                    VStack(spacing: Spacing.s) {
                        yearsChart(totals)
                        legend
                        yearsTable(totals)
                    }
                }

                if let year {
                    yearPicker(years)
                    yearSummary(year, previous: previous)
                    averageMonth(year)
                    categories(for: year.year)
                    biggestExpenses(in: year.year)
                }

                netWorthCard
            }
            .foregroundStyle(Theme.ink)
            .padding(Spacing.screen)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { t in
            TransactionEditor(existing: t)
        }
        .sheet(isPresented: $showingOneOffSettings) {
            OneOffSettings(excludedRaw: $excludedRaw, hidesRepeating: $hidesRepeating)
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
        .accessibilityLabel(totals.map { "\($0.year): income \(Money.format($0.income)), expenses \(Money.format($0.expenses))" }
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
                 ? "\(String(selectedYear)) so far" : String(selectedYear))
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
    private func yearSummary(_ year: YearTotals, previous: YearTotals?) -> some View {
        VStack(spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                stat("In", Money.format(year.income), tint: Theme.green)
                stat("Out", Money.format(year.expenses), tint: Theme.pink)
                stat("Left", Money.format(year.leftOver, showSign: true), tint: Theme.beige)
            }
            if let rate = year.savingsRate {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    ProgressView(value: min(max(rate, 0), 1))
                        .tint(Theme.incomeArc)
                    HStack {
                        Text("Kept \(rate.formatted(.percent.precision(.fractionLength(0)))) of the income")
                        Spacer()
                        if let previousRate = previous?.savingsRate {
                            Text("\(previousRate.formatted(.percent.precision(.fractionLength(0)))) in \(String(year.year - 1))")
                                .foregroundStyle(Theme.ink.opacity(0.5))
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                }
            }
        }
    }

    /// Income and expenses in an average month of the year (this year: the months so far).
    private func averageMonth(_ year: YearTotals) -> some View {
        let months = max(Insights.monthsCounted(in: year.year), 1)
        return card(title: "An average month") {
            VStack(spacing: Spacing.xs) {
                averageRow("In", year.income / months, color: Theme.okText)
                averageRow("Out", year.expenses / months, color: Theme.ink)
                Divider()
                averageRow("Left", year.leftOver / months, color: year.leftOver >= 0 ? Theme.okText : Theme.warningText,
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
    private func categories(for year: Int) -> some View {
        let slices = Stats.expensesByCategory(transactions, in: Insights.yearInterval(year), includeGiving: includeGiving)
        let before = Stats.expensesByCategory(transactions, in: Insights.yearInterval(year - 1), includeGiving: includeGiving)
        let total = max(slices.reduce(0) { $0 + $1.amountMinor }, 1)
        // Compare only when the year before has anything to compare with.
        let compares = !before.isEmpty
        return card(title: "Where the money went") {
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
                Text("\(ratio > 0 ? "▲" : "▼") \(abs(ratio).formatted(.percent.precision(.fractionLength(0))))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(ratio > 0 ? Theme.warningText : Theme.okText)
            }
        } else {
            Text("new")
                .font(.caption)
                .foregroundStyle(Theme.ink.opacity(0.45))
        }
    }

    /// The five largest one-off expenses of the year; tap one to open it. Anything that comes back
    /// month after month (rent, subscriptions, bills) is left out, so the list shows the purchases
    /// that stand out. The gear chooses categories to leave out too.
    private func biggestExpenses(in year: Int) -> some View {
        let interval = Insights.yearInterval(year)
        let excluded = Insights.ids(from: excludedRaw)
        let expenses = transactions
            .filter { $0.kind == .expense && Stats.isInside($0.date, interval) }
            .filter { t in includeGiving || !t.categoryParts.allSatisfy { Giving.isGiving($0.category) } }
        let candidates = expenses
            .filter { !Insights.isExcluded($0, excluded: excluded) }
            .filter { !hidesRepeating || !Insights.isRepeating($0, among: expenses) }
            .sorted { $0.amountMinor > $1.amountMinor }
        let biggest = candidates.prefix(oneOffLimit)
        let remaining = candidates.count - biggest.count
        let hidden = excluded.count + (hidesRepeating ? 1 : 0)
        return card(title: hidesRepeating ? "Biggest one-off expenses" : "Biggest expenses",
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
    private var netWorthCard: some View {
        let points = Insights.netWorth(accounts: accounts, transactions: transactions)
        let now = points.last?.amount ?? 0
        let yearAgo = points.count > 12 ? points[points.count - 13].amount : points.first?.amount
        return card(title: "Net worth", trailing: Money.format(now)) {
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
                                Text(points.count > 15 ? date.formatted(.dateTime.year(.twoDigits))
                                                       : date.formatted(.dateTime.month(.narrow)))
                            }
                        }
                    }
                }
                .chartYAxis { amountAxis }
                .frame(height: 180)
                .accessibilityLabel("Net worth over time, now \(Money.format(now))")

                if let yearAgo {
                    let change = now - yearAgo
                    Text("\(Money.format(change, showSign: true)) in the last 12 months. Everything counted in the total on the Accounts page: what you own minus what you owe.")
                        .font(.caption)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                }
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

    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]

    /// Expense categories, each top-level one followed by its sub-categories.
    private var expenseCategories: [MoneyCategory] {
        let usable = categories.filter { $0.kind == .expense && !$0.isArchived }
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
