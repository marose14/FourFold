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

    enum Range: String, CaseIterable, Identifiable {
        case year = "12 months"
        case all = "All"
        var id: String { rawValue }
    }

    private struct MonthAmount: Identifiable {
        let month: Date
        let amount: Int
        var id: Date { month }
    }

    private var calendar: Calendar { Calendar.current }
    private var category: MoneyCategory? { categories.first { $0.id == categoryID } }

    /// The part of an expense in this category or its sub-categories.
    private func amount(in t: MoneyTransaction, for category: MoneyCategory) -> Int {
        guard t.kind == .expense else { return 0 }
        return t.categoryParts
            .filter { $0.category?.id == category.id || $0.category?.parent?.id == category.id }
            .reduce(0) { $0 + $1.amountMinor }
    }

    var body: some View {
        if let category {
            content(category)
        } else {
            ContentUnavailableView("Category not found", systemImage: "questionmark.folder")
        }
    }

    private func content(_ category: MoneyCategory) -> some View {
        // Every expense in the category, with its part.
        let entries: [(transaction: MoneyTransaction, amount: Int)] = transactions.compactMap { t in
            let a = amount(in: t, for: category)
            return a > 0 ? (t, a) : nil
        }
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
                    ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                summary(entries, months: months, average: average)

                card(title: "Each month", trailing: "Average \(Money.format(average))") {
                    VStack(spacing: Spacing.s) {
                        chart(months, average: average, color: color)
                        HStack(spacing: 20) {
                            LegendItem(color: color, text: "Spent")
                            HStack(spacing: 6) {
                                Rectangle().fill(Theme.slate).frame(width: 14, height: 2)
                                Text("Average")
                            }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }

                yearsCard(entries)

                if category.parent == nil {
                    subcategoriesCard(category, entries: entries)
                }

                latestCard(entries)
            }
            .foregroundStyle(Theme.ink)
            .padding(Spacing.screen)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Trend")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { t in
            TransactionEditor(existing: t)
        }
        .onChange(of: range) { selectedMonth = nil }
    }

    // MARK: Months

    /// Each month in the period with what was spent (0 for months without anything).
    private func monthAmounts(_ entries: [(transaction: MoneyTransaction, amount: Int)]) -> [MonthAmount] {
        guard let thisMonth = calendar.dateInterval(of: .month, for: .now)?.start else { return [] }
        let start: Date = {
            switch range {
            case .year:
                return calendar.date(byAdding: .month, value: -11, to: thisMonth) ?? thisMonth
            case .all:
                let first = entries.map(\.transaction.date).min() ?? .now
                return calendar.dateInterval(of: .month, for: first)?.start ?? thisMonth
            }
        }()
        var result: [MonthAmount] = []
        var month = start
        while month <= thisMonth, result.count < 1200 {
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            let sum = entries.filter { $0.transaction.date >= month && $0.transaction.date < next }
                .reduce(0) { $0 + $1.amount }
            result.append(MonthAmount(month: month, amount: sum))
            month = next
        }
        return result
    }

    /// THIS MONTH / AVERAGE / HIGHEST in the period.
    private func summary(_ entries: [(transaction: MoneyTransaction, amount: Int)], months: [MonthAmount],
                         average: Int) -> some View {
        let thisMonth = months.last?.amount ?? 0
        let highest = months.max { $0.amount < $1.amount }
        return HStack(spacing: Spacing.s) {
            stat("This month", Money.format(thisMonth), tint: Theme.beige)
            stat("Average", Money.format(average), tint: Theme.slateLight.opacity(0.5))
            stat(highest.map { "Most · \($0.month.formatted(.dateTime.month(.abbreviated)))" } ?? "Most",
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
                        Text(long ? date.formatted(.dateTime.year(.twoDigits)) : date.formatted(.dateTime.month(.narrow)))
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
            Text(month.month.formatted(.dateTime.month(.wide).year()))
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .textCase(.uppercase)
                .foregroundStyle(Theme.ink.opacity(0.6))
            Text(Money.format(month.amount))
                .font(.subheadline.weight(.semibold).monospacedDigit())
            if average > 0 {
                Text("\(Money.format(abs(difference))) \(difference >= 0 ? "over" : "under") average")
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
    private func yearsCard(_ entries: [(transaction: MoneyTransaction, amount: Int)]) -> some View {
        let years = Insights.years(transactions)
        let totals = years.map { year -> (year: Int, total: Int) in
            let interval = Insights.yearInterval(year)
            return (year, entries.filter { Stats.isInside($0.transaction.date, interval) }.reduce(0) { $0 + $1.amount })
        }
        return card(title: "Every year", trailing: nil) {
            VStack(spacing: 0) {
                HStack {
                    Text("Year").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Total").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("A month").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Change").frame(maxWidth: .infinity, alignment: .trailing)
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
                                Text("\(ratio > 0 ? "▲" : "▼") \(abs(ratio).formatted(.percent.precision(.fractionLength(0))))")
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
    @ViewBuilder
    private func subcategoriesCard(_ category: MoneyCategory,
                                   entries: [(transaction: MoneyTransaction, amount: Int)]) -> some View {
        let children = categories.filter { $0.parent?.id == category.id && !$0.isArchived }
        if !children.isEmpty {
            let start = range == .year
                ? calendar.date(byAdding: .month, value: -11, to: calendar.dateInterval(of: .month, for: .now)?.start ?? .now)
                : nil
            let inRange = transactions.filter { t in start.map { t.date >= $0 } ?? true }
            let rows = children.map { child in
                (child: child, amount: inRange.reduce(0) { $0 + amount(in: $1, for: child) })
            }
            .sorted { $0.amount > $1.amount }
            card(title: "Sub-categories", trailing: nil) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.child.id) { index, row in
                        if index > 0 { Divider().padding(.leading, 40) }
                        NavigationLink {
                            CategoryTrendView(categoryID: row.child.id)
                        } label: {
                            HStack(spacing: Spacing.s) {
                                SymbolBadge(symbol: row.child.symbol, colorHex: row.child.colorHex, size: 28)
                                Text(row.child.name)
                                Spacer()
                                Text(Money.format(row.amount)).monospacedDigit()
                                Image(systemName: "chevron.right")
                                    .font(AppFont.icon(11, weight: .semibold))
                                    .foregroundStyle(Theme.ink.opacity(0.3))
                            }
                            .font(.subheadline)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// The ten latest expenses in the category; tap one to open it.
    private func latestCard(_ entries: [(transaction: MoneyTransaction, amount: Int)]) -> some View {
        let latest = entries.sorted { $0.transaction.date > $1.transaction.date }.prefix(10)
        return card(title: "Latest", trailing: nil) {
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
