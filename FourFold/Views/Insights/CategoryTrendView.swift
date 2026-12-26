import SwiftUI
import SwiftData
import Charts

/// One category over time: what was spent in it each month (sub-categories included), the
/// average month, every year's total compared with the year before, its sub-categories (each
/// opens its own trend) and the latest expenses. Opened from "Where the money went" in Insights.
struct CategoryTrendView: View {
    let categoryID: UUID

    @Query(sort: \MoneyTransaction.date) private var transactions: [MoneyTransaction]
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]

    @State private var range: Range = .year
    /// The tapped month, shown with its amount.
    @State private var selectedMonth: Date?
    @State private var editing: MoneyTransaction?
    /// The category's expenses, read once from the data (nil while loading); every tap
    /// (a bar, 12 months / All) works from this instead of reading all transactions again.
    @State private var cache: TrendCache?

    /// One expense in the category: its part, and how that part splits over the sub-categories.
    struct Entry {
        let transaction: MoneyTransaction
        let date: Date
        let amount: Int
        let byChild: [UUID: Int]
    }

    struct TrendCache {
        let entries: [Entry]
        let years: [Int]
    }

    /// Changes when transactions are added, changed or removed.
    private var dataVersion: Int {
        var hasher = Hasher()
        hasher.combine(categoryID)
        hasher.combine(transactions.count)
        for t in transactions { hasher.combine(t.updatedAt) }
        return hasher.finalize()
    }

    private func makeCache(for category: MoneyCategory) -> TrendCache {
        var entries: [Entry] = []
        for t in transactions where t.kind == .expense {
            var total = 0
            var byChild: [UUID: Int] = [:]
            for part in t.categoryParts {
                guard let c = part.category else { continue }
                if c.id == category.id {
                    total += part.amountMinor
                } else if c.parent?.id == category.id {
                    total += part.amountMinor
                    byChild[c.id, default: 0] += part.amountMinor
                }
            }
            if total != 0 {
                entries.append(Entry(transaction: t, date: t.date, amount: total, byChild: byChild))
            }
        }
        return TrendCache(entries: entries, years: Insights.years(transactions))
    }

    enum Range: String, CaseIterable, Identifiable {
        case year = "12 months"
        case all = "All"
        var title: String { self == .year ? L("12 months") : L("All") }
        var id: String { rawValue }
    }

    private struct MonthAmount: Identifiable {
        let month: Date
        let amount: Int
        var id: Date { month }
    }

    private var calendar: Calendar { Calendar.current }
    private var category: MoneyCategory? { categories.first { $0.id == categoryID } }

    var body: some View {
        Group {
            if let category, let cache {
                content(category, cache: cache)
            } else if category == nil {
                ContentUnavailableView("Category not found", systemImage: "questionmark.folder")
            } else {
                VStack(spacing: Spacing.s) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(Theme.slate)
                    Text("Reading your data…")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background.ignoresSafeArea())
            }
        }
        .navigationTitle("Trend")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: dataVersion) {
            guard let category else { return }
            // Let the page slide in (and the spinner show) before reading the data.
            if cache == nil { try? await Task.sleep(for: .milliseconds(250)) }
            cache = makeCache(for: category)
        }
    }

    private func content(_ category: MoneyCategory, cache: TrendCache) -> some View {
        let entries = cache.entries
        let months = monthAmounts(entries)
        let average = months.isEmpty ? 0 : months.reduce(0) { $0 + $1.amount } / months.count
        let color = Color(hex: category.colorHex)

        return ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                HStack(spacing: Spacing.s) {
                    SymbolBadge(symbol: category.symbol, colorHex: category.colorHex, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.name)
                            .font(AppFont.title)
                        if let parent = category.parent {
                            Text(parent.name)
                                .font(.footnote)
                                .foregroundStyle(Theme.ink.opacity(0.55))
                        }
                    }
                }

                Picker("Period", selection: $range) {
                    ForEach(Range.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                summary(entries, months: months, average: average)

                card(title: L("Each month"), trailing: L("Average \(Money.format(average))")) {
                    VStack(spacing: Spacing.s) {
                        chart(months, average: average, color: color)
                        HStack(spacing: 20) {
                            LegendItem(color: color, text: L("Spent"))
                            HStack(spacing: 6) {
                                Rectangle().fill(Theme.slate).frame(width: 14, height: 2)
                                Text("Average")
                            }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }

                yearsCard(entries, years: cache.years)

                if category.parent == nil {
                    subcategoriesCard(category, entries: entries)
                }

                latestCard(entries)
            }
            .foregroundStyle(Theme.ink)
            .padding(Spacing.screen)
        }
        .background(Theme.background.ignoresSafeArea())
        .opensTransaction($editing)
        .onChange(of: range) { selectedMonth = nil }
    }

    // MARK: Months

    /// Each month in the period with what was spent (0 for months without anything).
    private func monthAmounts(_ entries: [Entry]) -> [MonthAmount] {
        guard let thisMonth = calendar.dateInterval(of: .month, for: .now)?.start else { return [] }
        let start: Date = {
            switch range {
            case .year:
                return calendar.date(byAdding: .month, value: -11, to: thisMonth) ?? thisMonth
            case .all:
                let first = entries.map(\.date).min() ?? .now
                return calendar.dateInterval(of: .month, for: first)?.start ?? thisMonth
            }
        }()
        // Add each expense to its month once, then list the months in order.
        var sums: [Date: Int] = [:]
        for entry in entries where entry.date >= start {
            if let month = calendar.dateInterval(of: .month, for: entry.date)?.start {
                sums[month, default: 0] += entry.amount
            }
        }
        var result: [MonthAmount] = []
        var month = start
        while month <= thisMonth, result.count < 1200 {
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            result.append(MonthAmount(month: month, amount: sums[month] ?? 0))
            month = next
        }
        return result
    }

    /// THIS MONTH / AVERAGE / HIGHEST in the period.
    private func summary(_ entries: [Entry], months: [MonthAmount],
                         average: Int) -> some View {
        let thisMonth = months.last?.amount ?? 0
        let highest = months.max { $0.amount < $1.amount }
        return HStack(spacing: Spacing.s) {
            stat(L("This month"), Money.format(thisMonth), tint: Theme.beige)
            stat(L("Average"), Money.format(average), tint: Theme.slateLight.opacity(0.5))
            stat(highest.map { L("Most · \($0.month.text(.dateTime.month(.abbreviated)))") } ?? L("Most"),
                 Money.format(highest?.amount ?? 0), tint: Theme.pink)
        }
    }

    /// Bars per month in the category's colour, a dashed average line; tap a bar for its amount.
    private func chart(_ months: [MonthAmount], average: Int, color: Color) -> some View {
        let long = months.count > 15
        return Chart {
            ForEach(months) { month in
                BarMark(x: .value("Month", month.month, unit: .month),
                        y: .value("Spent", Double(month.amount) / 100))
                    .foregroundStyle(color.opacity(selectedMonth == nil || selectedMonth == month.month ? 1 : 0.35))
                    .cornerRadius(3)
            }
            if average > 0 {
                RuleMark(y: .value("Average", Double(average) / 100))
                    .foregroundStyle(Theme.slate)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            if let selectedMonth, let month = months.first(where: { $0.month == selectedMonth }) {
                RuleMark(x: .value("Month", month.month, unit: .month))
                    .foregroundStyle(.clear)
                    .annotation(position: .top, spacing: 0,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        bubble(month, average: average)
                    }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: long ? .year : .month)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(long ? date.text(.dateTime.year(.twoDigits)) : date.text(.dateTime.month(.narrow)))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(Money.plain(number)) }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let plot = proxy.plotFrame else { return }
                        let x = location.x - geo[plot].origin.x
                        guard let date = proxy.value(atX: x, as: Date.self),
                              let month = calendar.dateInterval(of: .month, for: date)?.start,
                              months.contains(where: { $0.month == month }) else {
                            withAnimation(.easeOut(duration: 0.15)) { selectedMonth = nil }
                            return
                        }
                        withAnimation(.easeOut(duration: 0.15)) {
                            selectedMonth = selectedMonth == month ? nil : month
                        }
                    }
            }
        }
        .sensoryFeedback(.selection, trigger: selectedMonth)
        .frame(height: 210)
        .accessibilityLabel("Spent each month, \(Money.format(average)) on average")
    }

    /// "MARCH 2026 · kr 3 200 · kr 400 over average".
    private func bubble(_ month: MonthAmount, average: Int) -> some View {
        let difference = month.amount - average
        return VStack(alignment: .leading, spacing: 2) {
            Text(month.month.heading(.dateTime.month(.wide).year()))
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .textCase(.uppercase)
                .foregroundStyle(Theme.ink.opacity(0.6))
            Text(Money.format(month.amount))
                .font(.subheadline.weight(.semibold).monospacedDigit())
            if average > 0 {
                Text(difference >= 0 ? "\(Money.format(abs(difference))) over average" : "\(Money.format(abs(difference))) under average")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(difference > 0 ? Theme.warningText : Theme.okText)
            }
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .fixedSize()
        .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: Theme.ink.opacity(0.12), radius: 8, y: 3)
    }

    // MARK: Years, sub-categories, latest

    /// Every year's total, its average month, and the change from the year before.
    private func yearsCard(_ entries: [Entry], years: [Int]) -> some View {
        var byYear: [Int: Int] = [:]
        for entry in entries { byYear[calendar.component(.year, from: entry.date), default: 0] += entry.amount }
        let totals = years.map { (year: $0, total: byYear[$0] ?? 0) }
        return card(title: L("Every year"), trailing: nil) {
            VStack(spacing: 0) {
                HStack {
                    Text("Year").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Total").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("A month").frame(maxWidth: .infinity, alignment: .trailing)
                    Text(L(LocalizedStringResource("change.fromYearBefore", defaultValue: "Change"))).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .textCase(.uppercase)
                .foregroundStyle(Theme.ink.opacity(0.55))
                .padding(.vertical, 6)
                ForEach(totals.reversed(), id: \.year) { row in
                    let months = max(Insights.monthsCounted(in: row.year), 1)
                    let before = totals.first { $0.year == row.year - 1 }?.total
                    Divider()
                    HStack {
                        Text(String(row.year)).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.plain(Double(row.total) / 100)).frame(maxWidth: .infinity, alignment: .trailing)
                        Text(Money.plain(Double(row.total / months) / 100)).frame(maxWidth: .infinity, alignment: .trailing)
                        Group {
                            if let before, before > 0 {
                                let ratio = Double(row.total - before) / Double(before)
                                Text("\(ratio > 0 ? "▲" : "▼") \(abs(ratio).text(.percent.precision(.fractionLength(0))))")
                                    .foregroundStyle(ratio > 0 ? Theme.warningText : Theme.okText)
                            } else {
                                Text("–").foregroundStyle(Theme.ink.opacity(0.35))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.footnote.monospacedDigit())
                    .padding(.vertical, 8)
                }
                if Insights.monthsCounted(in: Calendar.current.component(.year, from: .now)) < 12 {
                    Text("This year counts the months so far.")
                        .font(.caption)
                        .foregroundStyle(Theme.ink.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
            }
        }
    }

    /// A top-level category's sub-categories in the period, largest first; each opens its own trend.
    /// Archived ones are listed when they have expenses in the period, since the total counts them.
    /// Last comes "Other": what was put on the category itself, e.g. before it had sub-categories.
    @ViewBuilder
    private func subcategoriesCard(_ category: MoneyCategory, entries: [Entry]) -> some View {
        let start = range == .year
            ? calendar.date(byAdding: .month, value: -11, to: calendar.dateInterval(of: .month, for: .now)?.start ?? .now)
            : nil
        let sums = childSums(entries, from: start)
        let children = categories.filter { $0.parent?.id == category.id && (!$0.isArchived || sums[$0.id] != nil) }
        if !children.isEmpty {
            let rows = children.map { (child: $0, amount: sums[$0.id] ?? 0) }
                .sorted { $0.amount > $1.amount }
            let other = entries.filter { entry in start.map { entry.date >= $0 } ?? true }.reduce(0) { $0 + $1.amount }
                - sums.values.reduce(0, +)
            card(title: L("Sub-categories"), trailing: nil) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.child.id) { index, row in
                        if index > 0 { Divider().padding(.leading, 40) }
                        NavigationLink {
                            CategoryTrendView(categoryID: row.child.id)
                        } label: {
                            subcategoryRow(row.child.name, badge: row.child, amount: row.amount, opens: true)
                        }
                        .buttonStyle(.plain)
                    }
                    // Not a link: its trend is this page.
                    if other != 0 {
                        Divider().padding(.leading, 40)
                        subcategoryRow(L("Other"), badge: category, amount: other, opens: false)
                            .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func subcategoryRow(_ name: String, badge: MoneyCategory, amount: Int, opens: Bool) -> some View {
        HStack(spacing: Spacing.s) {
            SymbolBadge(symbol: badge.symbol, colorHex: badge.colorHex, size: 28)
            Text(name)
            Spacer()
            Text(Money.format(amount)).monospacedDigit()
            // Keeps its place when there is nothing to open, so the amounts line up.
            Image(systemName: "chevron.right")
                .font(AppFont.icon(11, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(opens ? 0.3 : 0))
                .accessibilityHidden(true)
        }
        .font(.subheadline)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    /// What was spent in each sub-category since `start` (all time when nil).
    private func childSums(_ entries: [Entry], from start: Date?) -> [UUID: Int] {
        var sums: [UUID: Int] = [:]
        for entry in entries where start.map({ entry.date >= $0 }) ?? true {
            for (child, amount) in entry.byChild { sums[child, default: 0] += amount }
        }
        return sums
    }

    /// The ten latest expenses in the category; tap one to open it.
    private func latestCard(_ entries: [Entry]) -> some View {
        let latest = entries.sorted { $0.date > $1.date }.prefix(10)
        return card(title: L("Latest"), trailing: nil) {
            VStack(spacing: 0) {
                ForEach(Array(latest.enumerated()), id: \.element.transaction.id) { index, entry in
                    if index > 0 { Divider().padding(.leading, 44) }
                    Button { editing = entry.transaction } label: {
                        TransactionRow(transaction: entry.transaction, partAmount: entry.amount)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
                if latest.isEmpty {
                    Text("Nothing spent in this category yet.")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: Parts

    private func card<Content: View>(title: String, trailing: String?,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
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
                .lineLimit(1)
                .minimumScaleFactor(0.7)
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
}
