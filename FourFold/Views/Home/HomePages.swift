import SwiftUI
import Charts

// MARK: - Shared: a month-by-month line chart page

/// One line on a `MonthLineChart`: an amount (minor units) for each month, in order.
struct MonthLineSeries {
    let name: String
    let color: Color
    let values: [Int]
    /// Dashed and without dots, for a plan rather than money that moved (the budget).
    var isPlan = false
    /// Colours the dots one by one instead of in the line's colour (e.g. by sign).
    var dotColor: ((Int) -> Color)? = nil
}

/// The home pages' line chart (standard Swift Charts look): month letters along the bottom,
/// amounts on the left, rounded lines with dots. Used by "Last 12 months" and "Difference",
/// so the two always look alike.
///
/// Tap a month to see its amounts in a bubble over the chart; tap it again (or outside the chart)
/// to hide it. Only taps: a sideways swipe still turns the home page.
struct MonthLineChart: View {
    /// The first day of each month, oldest first. A line may stop before the last one (months still to come).
    let months: [Date]
    let series: [MonthLineSeries]
    /// A line at 0, for amounts that can be negative.
    var showsZeroLine = false
    var accessibilityLabel: String

    /// The tapped month's key ("2026-03"), shown with its amounts.
    @State private var selectedMonth: String?

    /// One point on a line. `month` is a unique key per month ("2026-01"), so the months are
    /// evenly spaced categories; the axis shows just the month's letter.
    private struct Point: Identifiable {
        let month: String
        let series: String
        let amount: Double
        let minor: Int
        var id: String { "\(month)-\(series)" }
    }

    private static func key(_ date: Date) -> String {
        date.formatted(.iso8601.year().month())
    }

    /// "J", "F", "M"… for a month key.
    private func letter(for key: String) -> String {
        guard let month = months.first(where: { Self.key($0) == key }) else { return "" }
        return month.text(.dateTime.month(.narrow))
    }

    private var points: [Point] {
        series.flatMap { line in
            zip(months, line.values).map { month, value in
                Point(month: Self.key(month), series: line.name, amount: Double(value) / 100, minor: value)
            }
        }
    }

    private func line(named name: String) -> MonthLineSeries? {
        series.first { $0.name == name }
    }

    var body: some View {
        Chart {
            if series.allSatisfy({ $0.values.allSatisfy { $0 == 0 } }) {
                // Nothing yet: an unseen line higher up keeps 0 at the bottom instead of in the middle.
                RuleMark(y: .value("Amount", 1000))
                    .foregroundStyle(.clear)
                    .accessibilityHidden(true)
            }
            if showsZeroLine {
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(Theme.ink.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(points) { point in
                let line = line(named: point.series)
                let isPlan = line?.isPlan ?? false
                let ownDots = line?.dotColor != nil
                LineMark(x: .value("Month", point.month),
                         y: .value("Amount", point.amount))
                    .foregroundStyle(by: .value("Type", point.series))
                    .interpolationMethod(.monotone)
                    // A plan is not money that moved: dashed, without dots.
                    .lineStyle(isPlan
                               ? StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5])
                               : StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .symbol(by: .value("Type", point.series))
                    .symbolSize(isPlan || ownDots ? 0 : 30)
                if let dotColor = line?.dotColor {
                    PointMark(x: .value("Month", point.month),
                              y: .value("Amount", point.amount))
                        .foregroundStyle(dotColor(point.minor))
                        .symbolSize(45)
                }
                // The tapped month's dots grow, with a white ring.
                if point.month == selectedMonth, !isPlan {
                    PointMark(x: .value("Month", point.month),
                              y: .value("Amount", point.amount))
                        .foregroundStyle(.white)
                        .symbolSize(150)
                    PointMark(x: .value("Month", point.month),
                              y: .value("Amount", point.amount))
                        .foregroundStyle(line?.dotColor?(point.minor) ?? line?.color ?? Theme.ink)
                        .symbolSize(70)
                }
            }
            if let selectedMonth {
                RuleMark(x: .value("Month", selectedMonth))
                    .foregroundStyle(Theme.ink.opacity(0.25))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .zIndex(1)   // the bubble sits over the lines and dots
                    .annotation(position: .top, spacing: 0,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        valueBubble(for: selectedMonth)
                    }
            }
        }
        .chartForegroundStyleScale(domain: series.map(\.name), range: series.map(\.color))
        .chartSymbolScale(domain: series.map(\.name), range: series.map { _ in BasicChartSymbolShape.circle })
        .chartLegend(.hidden)
        .chartXScale(domain: months.map(Self.key))
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    Text(letter(for: value.as(String.self) ?? ""))
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(Money.plain(number))
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        select(at: location, proxy: proxy, geo: geo)
                    }
            }
        }
        .onChange(of: months) { selectedMonth = nil }
        .sensoryFeedback(.selection, trigger: selectedMonth)
        .accessibilityLabel(accessibilityLabel)
    }

    /// The month under a tap: picks it, or hides the bubble when it was already picked
    /// or the tap is outside the months.
    private func select(at location: CGPoint, proxy: ChartProxy, geo: GeometryProxy) {
        guard let plot = proxy.plotFrame else { return }
        let frame = geo[plot]
        let x = location.x - frame.origin.x
        guard x >= 0, x <= frame.width, let month = proxy.value(atX: x, as: String.self) else {
            withAnimation(.easeOut(duration: 0.15)) { selectedMonth = nil }
            return
        }
        withAnimation(.easeOut(duration: 0.15)) {
            selectedMonth = selectedMonth == month ? nil : month
        }
    }

    /// "March 2026" over each line's amount that month, e.g. "● Income  kr 43 200".
    private func valueBubble(for key: String) -> some View {
        let index = months.firstIndex { Self.key($0) == key }
        return VStack(alignment: .leading, spacing: 4) {
            if let index {
                Text(months[index].heading(.dateTime.month(.wide).year()))
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.ink.opacity(0.6))
                ForEach(series.indices, id: \.self) { i in
                    let line = series[i]
                    if index < line.values.count {
                        let value = line.values[index]
                        HStack(spacing: 6) {
                            Circle()
                                .fill(line.dotColor?(value) ?? line.color)
                                .frame(width: 8, height: 8)
                            Text(line.name)
                                .foregroundStyle(Theme.ink.opacity(0.7))
                            Spacer(minLength: Spacing.s)
                            Text(Money.format(value, showSign: line.dotColor != nil))
                                .monospacedDigit()
                                .foregroundStyle(Theme.ink)
                        }
                        .font(.footnote)
                    }
                }
            }
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .frame(minWidth: 160)
        .fixedSize()
        .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: Theme.ink.opacity(0.12), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }
}

/// A home page with a `MonthLineChart`: the title (plain, or with a choice of year), an optional line above the chart (e.g. a total),
/// the chart as tall as there is room for, its legend, and the Include giving switch.
struct MonthChartPage<Header: View>: View {
    let title: String
    /// Lets you change the year in the title (`title` isn't shown then).
    var choice: Binding<YearChoice>? = nil
    let months: [Date]
    let series: [MonthLineSeries]
    /// The legend: a dot and a name each.
    let legend: [(color: Color, text: String)]
    var showsZeroLine = false
    var accessibilityLabel: String
    @Binding var includeGiving: Bool
    @ViewBuilder var header: () -> Header

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let choice {
                    YearTitle(choice: choice, newest: .last12Months)
                } else {
                    PageTitle(text: title)
                }
            }
            .homeTitleRow()

            header()

            GeometryReader { geo in
                // As tall as the space allows, but not much taller than wide.
                let chartHeight = max(min(geo.size.height - 70, (geo.size.width - 2 * Spacing.screen) * 1.15), 160)
                VStack(spacing: Spacing.l) {
                    MonthLineChart(months: months, series: series, showsZeroLine: showsZeroLine,
                                   accessibilityLabel: accessibilityLabel)
                        .frame(height: chartHeight)
                    HStack(spacing: 20) {
                        ForEach(legend.indices, id: \.self) { index in
                            LegendItem(color: legend[index].color, text: legend[index].text)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, Spacing.screen)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            GivingNote(includeGiving: includeGiving)
        }
    }
}

extension MonthChartPage where Header == EmptyView {
    init(title: String, choice: Binding<YearChoice>? = nil, months: [Date], series: [MonthLineSeries], legend: [(color: Color, text: String)],
         showsZeroLine: Bool = false, accessibilityLabel: String, includeGiving: Binding<Bool>) {
        self.init(title: title, choice: choice, months: months, series: series, legend: legend, showsZeroLine: showsZeroLine,
                  accessibilityLabel: accessibilityLabel, includeGiving: includeGiving) { EmptyView() }
    }
}

// MARK: - Page 1: Difference (income − expenses)

/// What was left each month: income minus expenses. Above 0 (green dot) more came in than
/// went out; below 0 (pink dot) more went out. The total and the monthly average for the
/// 12 months (or the year picked in the title) are shown on top; the average is also a dashed line.
struct DifferencePage: View {
    @Binding var choice: YearChoice
    let points: [MonthPoint]
    /// Money paid into mortgage accounts, split into the regular repayment and extra payments
    /// (nil without mortgage groups).
    var repayments: Mortgages.Payments? = nil
    /// Count the regular repayments as money spent here: what is paid down every month isn't left
    /// over to use. Extra payments (well above the usual repayment) are not counted: they are money
    /// that was left over and put into the home, like saving. Only this page does this; everywhere
    /// else a repayment is a transfer.
    @Binding var countsRepayments: Bool
    @Binding var includeGiving: Bool

    private var differences: [Int] {
        points.indices.map { i in
            let paid = countsRepayments ? (repayments?.regular[safe: i] ?? 0) : 0
            return points[i].income - points[i].expenses - paid
        }
    }
    private var spokenLabel: String {
        let total = Money.format(total, showSign: true), average = Money.format(average, showSign: true)
        if case .year(let year) = choice {
            return L("Income minus expenses in \(String(year)), \(total) in all, \(average) a month on average")
        }
        return L("Income minus expenses for the last 12 months, \(total) in all, \(average) a month on average")
    }
    /// "Not counted: kr 60 000 paid down in 12 months", or "in 2025".
    private func notCounted(_ paid: String) -> String {
        if case .year(let year) = choice { return L("Not counted: \(paid) paid down in \(String(year))") }
        return L("Not counted: \(paid) paid down in 12 months")
    }
    private var total: Int { differences.reduce(0, +) }
    /// The average of the months shown, this month included but not the ones still to come.
    private var average: Int {
        differences.isEmpty ? 0 : Int((Double(total) / Double(differences.count)).rounded())
    }

    var body: some View {
        let months = choice.chartMonths(for: points)
        return MonthChartPage(title: choice.title,
                       choice: $choice,
                       months: months,
                       series: [MonthLineSeries(name: L("Difference"), color: Theme.slateLight, values: differences,
                                                dotColor: { $0 >= 0 ? Theme.incomeChart : Theme.expenseChart }),
                                MonthLineSeries(name: L("Average"), color: Theme.slate,
                                                values: months.map { _ in average }, isPlan: true)],
                       legend: [(Theme.incomeChart, L("More in")), (Theme.expenseChart, L("More out")), (Theme.slate, L("Average"))],
                       showsZeroLine: true,
                       accessibilityLabel: spokenLabel,
                       includeGiving: $includeGiving) {
            // The title is the period, so what the chart shows is said here.
            Text("Difference")
                .font(AppFont.title)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)

            if let year = choice.emptyYear(points) { EmptyYearNote(year: year) }

            // "TOTAL +kr 128 288 · AVERAGE +kr 10 691" for the 12 months.
            HStack(spacing: 6) {
                Text("TOTAL")
                    .tracking(Tracking.caps)
                    .foregroundStyle(.secondary)
                Text(Money.format(total, showSign: true))
                    .foregroundStyle(total >= 0 ? Theme.okText : Theme.warningText)
                Text("·")
                    .foregroundStyle(.secondary)
                Text("AVERAGE")
                    .tracking(Tracking.caps)
                    .foregroundStyle(.secondary)
                Text(Money.format(average, showSign: true))
                    .foregroundStyle(average >= 0 ? Theme.okText : Theme.warningText)
            }
            .font(.subheadline.monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.xs)

            // With mortgages: a switch that says whether their payments count as spent here.
            if let repayments {
                let paid = repayments.regularTotal
                Toggle(isOn: $countsRepayments.animation(.easeInOut(duration: 0.3))) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Loan payments count as spent")
                            .font(.footnote)
                            .foregroundStyle(Theme.ink.opacity(0.75))
                        Text(countsRepayments
                             ? L("\(Money.format(paid)) taken off (about \(Money.format(repayments.usual)) a month)")
                             : notCounted(Money.format(paid)))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Theme.ink.opacity(0.5))
                        if repayments.extra > 0 {
                            Text("\(Money.format(repayments.extra)) in extra payments never counted")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Theme.ink.opacity(0.5))
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .toggleStyle(.switch)
                .tint(Theme.slate)
                .controlSize(.mini)
                .padding(.horizontal, Spacing.screen + Spacing.s)
                .padding(.top, Spacing.xs)
                .sensoryFeedback(.selection, trigger: countsRepayments)
            }
        }
    }
}

extension Array {
    /// The element at `index`, or nil when it is out of range.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Page 2: Last 12 months, or one year

/// Income and expenses per month as two lines, for the last 12 months or the year picked in the title. When there are budgets, an orange dashed line
/// shows what you plan to spend each month, to compare expenses against.
struct TrendPage: View {
    @Binding var choice: YearChoice
    let points: [MonthPoint]
    /// All budgets together, per month (see `Stats.monthlyBudget`); 0 hides the line.
    var monthlyBudget: Int = 0
    /// Whether income and expenses count giving; the switch under the chart.
    @Binding var includeGiving: Bool

    private var spokenLabel: String {
        let budget = Money.format(monthlyBudget)
        if case .year(let year) = choice {
            return monthlyBudget > 0
                ? L("Income and expenses in \(String(year)), with your monthly budget of \(budget)")
                : L("Income and expenses in \(String(year))")
        }
        return monthlyBudget > 0
            ? L("Income and expenses for the last 12 months, with your monthly budget of \(budget)")
            : L("Income and expenses for the last 12 months")
    }

    var body: some View {
        let months = choice.chartMonths(for: points)
        var series = [MonthLineSeries(name: TransactionKind.income.pluralTitle, color: Theme.incomeChart, values: points.map(\.income)),
                      MonthLineSeries(name: L("Expenses"), color: Theme.expenseChart, values: points.map(\.expenses))]
        var legend: [(color: Color, text: String)] = [(Theme.incomeChart, TransactionKind.income.pluralTitle), (Theme.expenseChart, L("Expenses"))]
        if monthlyBudget > 0 {
            series.append(MonthLineSeries(name: L("Budget"), color: Theme.budgetChart,
                                          values: months.map { _ in monthlyBudget }, isPlan: true))
            legend.append((Theme.budgetChart, L("Budget")))
        }
        return MonthChartPage(title: choice.title,
                              choice: $choice,
                              months: months,
                              series: series,
                              legend: legend,
                              // More money back than spent puts a month below 0.
                              showsZeroLine: points.contains { $0.income < 0 || $0.expenses < 0 },
                              accessibilityLabel: spokenLabel,
                              includeGiving: $includeGiving) {
            if let year = choice.emptyYear(points) { EmptyYearNote(year: year) }
        }
    }
}

/// Under the title of a chart for a year without any money in or out.
private struct EmptyYearNote: View {
    let year: String

    var body: some View {
        Text("No income or expenses in \(year)")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.top, Spacing.xs)
    }
}

extension View {
    /// The top row of a home page: level with the ☰ button, with room for it on both sides.
    func homeTitleRow() -> some View {
        frame(maxWidth: .infinity)
            .frame(height: Size.tapTarget)
            .padding(.horizontal, Size.tapTarget + Spacing.xs)
    }
}

/// At the bottom of the home pages that count money: nothing normally, and a small
/// "WITHOUT GIVING" note when giving is left out (the Include giving switch in the ☰ menu),
/// so the amounts are never mistaken for the full ones.
struct GivingNote: View {
    let includeGiving: Bool

    var body: some View {
        Group {
            if includeGiving {
                Color.clear.frame(height: 0)
            } else {
                Label("Without giving", systemImage: "heart.slash")
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.ink.opacity(0.55))
                    .accessibilityLabel("Giving is left out. Change it in the menu.")
            }
        }
        .padding(.top, Spacing.m)
        .padding(.bottom, Spacing.xs)
    }
}

struct LegendItem: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(text)
        }
    }
}

// MARK: - Page 2: This month (income vs. expenses)

struct MonthPage: View {
    /// First day of the month shown; changed with the title.
    @Binding var month: Date
    let income: Int
    let expenses: Int
    /// Whether the amounts count giving; the switch under the gauge.
    @Binding var includeGiving: Bool
    /// Unpaid bills; when there are any, a warning sits above the gauge.
    var billsDue = 0
    var onBillsDue: () -> Void = {}
    var onAdd: () -> Void

    /// How much of this month's income has been spent.
    private var fraction: Double {
        if income > 0 { return Double(expenses) / Double(income) }
        return expenses > 0 ? 1 : 0
    }

    var body: some View {
        VStack(spacing: 0) {
            MonthTitle(month: $month)
                .homeTitleRow()

            if billsDue > 0 {
                BillsDueBanner(count: billsDue, action: onBillsDue)
                    .padding(.horizontal, Spacing.screen)
                    .padding(.top, Spacing.s)
            }

            GaugeWithLabels(
                left: GaugeSide(title: L("Spent"), value: Money.format(expenses), color: Theme.expenseText),
                right: GaugeSide(title: L("Income"), value: Money.format(income), color: Theme.incomeText)
            ) {
                ArcGauge(fraction: fraction, progressColor: Theme.expenseArc, remainderColor: Theme.incomeArc) {
                    AddCircleButton(action: onAdd)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Spent \(Money.format(expenses)), income \(Money.format(income))")

            GivingNote(includeGiving: includeGiving)
        }
    }
}

/// One side of a gauge: a small caption over an amount, e.g. "SPENT / kr 21 426".
struct GaugeSide {
    let title: String
    let value: String
    let color: Color
}

/// A gauge with a caption and amount under each end of the ring.
/// Takes all the space it is given: the ring grows to fit (up to `Size.gaugeMax`) and sits in the middle.
struct GaugeWithLabels<Gauge: View>: View {
    let left: GaugeSide
    let right: GaugeSide
    @ViewBuilder var gauge: () -> Gauge

    var body: some View {
        GeometryReader { geo in
            let size = max(min(geo.size.width - 2 * Spacing.xl, geo.size.height - 70, Size.gaugeMax), 120)
            // The labels tuck into the gap at the bottom of the ring (the gap is about 15 % of its height).
            let tuck = max(size * 0.146 - Size.gaugeLine - 6, 0)
            VStack(spacing: -tuck) {
                gauge()
                    .frame(width: size, height: size)
                HStack(alignment: .bottom) {
                    label(left, alignment: .leading)
                    Spacer(minLength: Spacing.m)
                    label(right, alignment: .trailing)
                }
                .padding(.horizontal, Spacing.screen)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func label(_ side: GaugeSide, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(side.title.uppercased())
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .foregroundStyle(Theme.ink.opacity(0.55))
            Text(side.value)
                .font(AppFont.gaugeValue)
                .foregroundStyle(side.color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Page 3: This month by category ("cake diagram")

struct CategoryPage: View {
    /// First day of the month shown; the same month as the "This month" page.
    @Binding var month: Date
    /// Top-level categories, largest first.
    let slices: [CategorySlice]
    /// Whether giving categories are counted; the switch under the list.
    @Binding var includeGiving: Bool
    /// The month's expenses, for the list under the pie.
    var expenses: [MoneyTransaction] = []
    /// The sub-category slices of a top-level slice that has sub-categories.
    var breakdown: (CategorySlice) -> [CategorySlice]

    /// The category opened to show its sub-categories.
    @State private var opened: CategorySlice?
    /// A tapped slice, shown with its name and share; the others are dimmed.
    @State private var highlightedID: String?
    /// A transaction in the list, opened to change it.
    @State private var editing: MoneyTransaction?

    private let legendHeight: CGFloat = 160

    private var shown: [CategorySlice] { opened.map(breakdown) ?? slices }
    private var total: Int { shown.reduce(0) { $0 + $1.amountMinor } }
    /// What the whole pie stands for: the categories money was spent in. One with more money back
    /// than spent can't be a slice; it is only in the list under the pie.
    private var pieTotal: Int { shown.reduce(0) { $0 + max($1.amountMinor, 0) } }

    var body: some View {
        let items = shown
        let openable = openableIDs(items)
        let listed = listedSlice(items)

        VStack(spacing: 0) {
            MonthTitle(month: $month)
                .homeTitleRow()

            GeometryReader { geo in
                // The pie grows to fill the space above the list (up to `Size.pieMax`).
                // The page scrolls when a slice's transactions are listed under it.
                let pieSize = max(min(geo.size.width - 2 * 56, geo.size.height - legendHeight - 28 - 2 * Spacing.l, Size.pieMax), 140)
                ScrollViewReader { proxy in
                ScrollView {
                VStack(spacing: Spacing.l) {
                    header(items)
                        .frame(height: 28)

                    // The pie for "all" and for each opened category has its own identity, so changing
                    // between them swipes the old pie up and fades the new one in.
                    ZStack {
                        Group {
                            if pieTotal == 0 {
                                emptyPie(items)
                            } else {
                                pie(items)
                            }
                }
                .id(opened?.id ?? "all")
                .transition(.pieSwap)
            }
            .frame(width: pieSize, height: pieSize)

            ZStack(alignment: .top) {
                legend(items, openable: openable)
                    .id(opened?.id ?? "all")
                    .transition(.legendSwap)
            }
            .padding(.horizontal, 22)

                    if let listed {
                        // A marker at the top of the list, to scroll to.
                        Color.clear.frame(height: 0).id("list")
                        transactionList(listed)
                            .padding(.horizontal, Spacing.screen)
                            .padding(.top, -Spacing.l)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, Spacing.m)
                }
                .scrollIndicators(.hidden)
                .onChange(of: highlightedID) { _, id in
                    // A tapped slice brings its list up into view, keeping the lower part of the pie and the
                    // names above it (a moment later, once the list is on the page). Opening a category doesn't
                    // scroll, so its new pie stays in view with its transactions below.
                    guard id != nil else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        withAnimation(.easeInOut(duration: 0.4)) {
                            proxy.scrollTo("list", anchor: UnitPoint(x: 0.5, y: 0.55))
                        }
                    }
                }
                }
            }

            GivingNote(includeGiving: includeGiving)
        }
        .sheet(item: $editing) { t in
            TransactionEditor(existing: t)
        }
        .onChange(of: month) { highlightedID = nil }
        .onChange(of: slices.map(\.id)) { _, ids in
            // An opened category that is no longer in the pie (e.g. Giving, switched off) closes.
            if let opened, !ids.contains(opened.id) {
                withAnimation { self.opened = nil }
            }
            if let highlightedID, !ids.contains(highlightedID), opened == nil { self.highlightedID = nil }
        }
    }

    // MARK: Parts

    @ViewBuilder
    private func header(_ items: [CategorySlice]) -> some View {
        let highlighted = items.first { $0.id == highlightedID }
        HStack(spacing: 6) {
            if let opened {
                Button {
                    withAnimation { self.opened = nil; highlightedID = nil }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(AppFont.icon(13, weight: .semibold))
                        Text(opened.name.uppercased())
                            .tracking(Tracking.caps)
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: Size.tapTarget)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Back to all categories")
                Text("·").foregroundStyle(.secondary)
            }
            if let highlighted {
                Text(highlighted.name)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(highlighted.amountMinor > 0
                     ? "\(Money.format(highlighted.amountMinor)) · \(percent(highlighted))"
                     : Money.format(highlighted.amountMinor))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(opened == nil ? L("TOTAL \(Money.format(total))") : Money.format(total))
                    .tracking(opened == nil ? Tracking.caps : 0)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline.monospacedDigit())
        .padding(.horizontal, Spacing.screen)
    }

    private func pie(_ items: [CategorySlice]) -> some View {
        Chart(items.filter { $0.amountMinor > 0 }) { slice in
            SectorMark(angle: .value("Amount", slice.amountMinor),
                       outerRadius: .ratio(slice.id == highlightedID ? 1 : 0.94),
                       angularInset: 1.5)
                .foregroundStyle(Color(hex: slice.colorHex))
                .cornerRadius(3)
                .opacity(highlightedID == nil || highlightedID == slice.id ? 1 : 0.35)
        }
        .chartLegend(.hidden)
        .overlay {
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        if let slice = slice(at: location, in: geo.size, items: items) {
                            select(slice, in: items)
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) { highlightedID = nil }
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(items.map { "\($0.name) \(Money.format($0.amountMinor))" }.joined(separator: ", "))
    }

    private func emptyPie(_ items: [CategorySlice]) -> some View {
        ZStack {
            Circle().fill(Theme.beige)
            Text(!items.isEmpty ? L("MORE BACK\nTHAN SPENT") : opened.map { L("NO \($0.name.uppercased())\nTHIS MONTH") } ?? L("NO EXPENSES\nTHIS MONTH"))
                .multilineTextAlignment(.center)
                .font(.system(size: 16))
                .foregroundStyle(Theme.ink)
                .padding(24)
        }
    }

    /// Every slice, two per row.
    private func legend(_ items: [CategorySlice], openable: Set<String>) -> some View {
        let grid = LazyVGrid(columns: [GridItem(.flexible(), spacing: 20, alignment: .top),
                                       GridItem(.flexible(), alignment: .top)],
                             alignment: .leading, spacing: 6) {
            ForEach(items) { slice in
                Button {
                    select(slice, in: items)
                } label: {
                    legendRow(slice, canOpen: openable.contains(slice.id))
                }
                .buttonStyle(.plain)
            }
        }
        return grid
    }

    private func legendRow(_ slice: CategorySlice, canOpen: Bool) -> some View {
        return HStack(spacing: 6) {
            Circle()
                .fill(Color(hex: slice.colorHex))
                .frame(width: 10, height: 10)
            Text(slice.name)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Theme.ink)
            if canOpen {
                Image(systemName: "chevron.right")
                    .font(AppFont.icon(9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            // No "kr" here: the total above says it, and it leaves room for the names.
            Text(Money.plain(Double(slice.amountMinor) / 100))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .layoutPriority(1)
        }
        .font(.caption)
        .frame(minHeight: 22)
        .opacity(highlightedID == nil || highlightedID == slice.id ? 1 : 0.4)
        .contentShape(Rectangle())
        .accessibilityHint(canOpen ? "Shows its sub-categories" : "")
    }

    // MARK: Behaviour

    /// The top-level slices worth opening: those whose spending this month is spread over
    /// more than one sub-category. Opening the others would only show the same slice again.
    private func openableIDs(_ items: [CategorySlice]) -> Set<String> {
        guard opened == nil else { return [] }
        return Set(items.filter { $0.hasChildren && breakdown($0).count > 1 }.map(\.id))
    }

    /// A category spread over sub-categories opens them; any other slice is highlighted (tap again to clear).
    private func select(_ slice: CategorySlice, in items: [CategorySlice]) {
        if openableIDs(items).contains(slice.id) {
            withAnimation {
                highlightedID = nil
                opened = slice
            }
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                highlightedID = highlightedID == slice.id ? nil : slice.id
            }
        }
    }

    /// The slice under a tap. The pie starts at 12 o'clock and runs clockwise, largest slice first.
    private func slice(at point: CGPoint, in size: CGSize, items: [CategorySlice]) -> CategorySlice? {
        let dx = point.x - size.width / 2
        let dy = point.y - size.height / 2
        guard hypot(dx, dy) <= min(size.width, size.height) / 2, pieTotal > 0 else { return nil }
        var angle = atan2(dx, -dy)
        if angle < 0 { angle += 2 * .pi }
        let target = angle / (2 * .pi) * Double(pieTotal)
        let drawn = items.filter { $0.amountMinor > 0 }
        var running = 0.0
        for slice in drawn {
            running += Double(slice.amountMinor)
            if target <= running { return slice }
        }
        return drawn.last
    }

    // MARK: Transactions under the pie

    /// Whose transactions to list: the highlighted slice, else the opened category as a whole.
    private func listedSlice(_ items: [CategorySlice]) -> CategorySlice? {
        items.first { $0.id == highlightedID } ?? opened
    }

    /// Whether a part of an expense belongs to the slice. Top-level slices take whole categories
    /// with their sub-categories; inside an opened category, a slice is one sub-category, and
    /// "Other" is what was put on the opened category itself.
    private func belongs(_ category: MoneyCategory?, to slice: CategorySlice) -> Bool {
        let isTopLevel = opened == nil || slice.id == opened?.id
        if isTopLevel {
            if slice.categoryID == nil { return category == nil }    // Uncategorized
            return category?.root.id == slice.categoryID
        }
        if slice.categoryID == nil { return category?.id == opened?.categoryID }   // Other
        return category?.id == slice.categoryID
    }

    /// The month's expenses in the slice, newest first, each with its part (all of it unless split).
    private func entries(for slice: CategorySlice) -> [(transaction: MoneyTransaction, amount: Int)] {
        expenses.compactMap { t in
            let amount = t.categoryParts
                .filter { belongs($0.category, to: slice) && (includeGiving || !Giving.isGiving($0.category)) }
                .reduce(0) { $0 + $1.amountMinor }
            return amount != 0 ? (t, amount) : nil
        }
        .sorted { $0.transaction.date > $1.transaction.date }
    }

    /// "TRANSPORT · 4", then the transactions in a white card. Tap one to change it.
    private func transactionList(_ slice: CategorySlice) -> some View {
        let rows = entries(for: slice)
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                Text(slice.name.uppercased())
                    .tracking(Tracking.caps)
                Spacer()
                Text(rows.count == 1 ? "1 transaction" : "\(rows.count) transactions")
                    .foregroundStyle(.secondary)
            }
            .font(AppFont.caption)
            .foregroundStyle(Theme.ink.opacity(0.7))
            .padding(.horizontal, Spacing.xxs)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.transaction.id) { index, row in
                    if index > 0 {
                        Divider().padding(.leading, 56)
                    }
                    Button {
                        editing = row.transaction
                    } label: {
                        TransactionRow(transaction: row.transaction, partAmount: row.amount)
                            .padding(.horizontal, Spacing.s)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(.white, in: RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous))
        }
        .foregroundStyle(Theme.ink)
    }

    private func percent(_ slice: CategorySlice) -> String {
        (Double(slice.amountMinor) / Double(max(pieTotal, 1))).text(.percent.precision(.fractionLength(0)))
    }
}

private extension AnyTransition {
    /// The old pie slides up and fades; the new one fades in once it is gone.
    static var pieSwap: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.85))
                .animation(.easeOut(duration: 0.35).delay(0.2)),
            removal: .offset(y: -110).combined(with: .opacity)
                .animation(.easeIn(duration: 0.25)))
    }

    static var legendSwap: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.25)),
            removal: .opacity.animation(.easeIn(duration: 0.15)))
    }
}

// MARK: - Page 4: Left to give (the giving bucket)

/// What is left in the giving bucket, with this year's given vs. set aside around the gauge.
/// The "+" adds a gift (an expense in the giving category).
struct GivingPage: View {
    /// The year shown, or all time; changed with the title.
    @Binding var choice: YearChoice
    /// Set aside and given in that year (or all time).
    let summary: Giving.Summary
    var onAdd: () -> Void

    /// For a year: what that year added to the bucket (set aside − given that year),
    /// so the years add up to the all-time total. For all time: what is in the bucket now.
    private var leftTitle: String {
        switch choice {
        case .allTime, .last12Months: return L("Left to give")
        case .year(let year) where year >= YearPicker.currentYear: return L("Left from this year")
        case .year(let year): return L("Left from \(String(year))")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            YearTitle(choice: $choice)
                .homeTitleRow()

            VStack(spacing: 2) {
                Text(leftTitle.uppercased())
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink.opacity(0.55))
                Text(Money.format(summary.left))
                    .font(AppFont.largeValue)
                    .foregroundStyle(Theme.ink)
            }
            .accessibilityElement(children: .combine)

            GaugeWithLabels(
                left: GaugeSide(title: L("Given"), value: Money.format(summary.given), color: Theme.expenseText),
                right: GaugeSide(title: L("Set aside"), value: Money.format(summary.setAside), color: Theme.incomeText)
            ) {
                ArcGauge(fraction: Double(summary.given) / Double(max(summary.setAside, 1)),
                         progressColor: Theme.expenseArc,
                         remainderColor: Theme.incomeArc) {
                    AddCircleButton(accessibilityText: L("Add a gift"), action: onAdd)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(choice.title): given \(Money.format(summary.given)), put in the bucket \(Money.format(summary.setAside))")
        }
    }
}
