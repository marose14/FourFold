import SwiftUI
import Charts

// MARK: - Page 1: Last 12 months

/// Income and expenses per month as two lines (standard Swift Charts look),
/// with month letters along the bottom and amounts on the left. When there are budgets,
/// an orange dashed line shows what you plan to spend each month, to compare expenses against.
struct TrendPage: View {
    let points: [MonthPoint]
    /// All budgets together, per month (see `Stats.monthlyBudget`); 0 hides the line.
    var monthlyBudget: Int = 0
    /// Whether income and expenses count giving; the switch under the chart.
    @Binding var includeGiving: Bool

    /// One point on a line: a month's income or expenses. `month` is a unique key per month ("2026-01"),
    /// so the months are evenly spaced categories; the axis shows just the month's letter.
    private struct Point: Identifiable {
        let month: String
        let type: String
        let amount: Double
        var id: String { "\(month)-\(type)" }
    }

    private static func key(_ date: Date) -> String {
        date.formatted(.iso8601.year().month())
    }

    /// "J", "F", "M"… for a month key.
    private func letter(for key: String) -> String {
        guard let point = points.first(where: { Self.key($0.monthStart) == key }) else { return "" }
        return point.monthStart.formatted(.dateTime.month(.narrow))
    }

    private static let income = "Income"
    private static let expenses = "Expenses"
    private static let budget = "Budget"

    private var chartPoints: [Point] {
        points.flatMap { point in
            [Point(month: Self.key(point.monthStart), type: Self.income, amount: Double(point.income) / 100),
             Point(month: Self.key(point.monthStart), type: Self.expenses, amount: Double(point.expenses) / 100)]
            + (monthlyBudget > 0
               ? [Point(month: Self.key(point.monthStart), type: Self.budget, amount: Double(monthlyBudget) / 100)]
               : [])
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(text: "Last 12 months")
                .homeTitleRow()

            GeometryReader { geo in
                // As tall as the space allows, but not much taller than wide.
                let chartHeight = max(min(geo.size.height - 70, (geo.size.width - 2 * Spacing.screen) * 1.15), 160)
                VStack(spacing: Spacing.l) {
                    chart
                        .frame(height: chartHeight)
                    HStack(spacing: 20) {
                        LegendItem(color: Theme.incomeChart, text: Self.income)
                        LegendItem(color: Theme.expenseChart, text: Self.expenses)
                        if monthlyBudget > 0 {
                            LegendItem(color: Theme.budgetChart, text: Self.budget)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, Spacing.screen)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            IncludeGivingSwitch(isOn: $includeGiving)
        }
    }

    private var chart: some View {
        Chart(chartPoints) { point in
            LineMark(x: .value("Month", point.month),
                     y: .value("Amount", point.amount))
                .foregroundStyle(by: .value("Type", point.type))
                .interpolationMethod(.monotone)
                // The budget is a plan, not money that moved: dashed, without dots.
                .lineStyle(point.type == Self.budget
                           ? StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5])
                           : StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .symbol(by: .value("Type", point.type))
                .symbolSize(point.type == Self.budget ? 0 : 30)
        }
        .chartForegroundStyleScale([Self.income: Theme.incomeChart, Self.expenses: Theme.expenseChart,
                                    Self.budget: Theme.budgetChart])
        .chartSymbolScale([Self.income: .circle, Self.expenses: .circle, Self.budget: .circle])
        .chartLegend(.hidden)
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
        .accessibilityLabel(monthlyBudget > 0
                            ? "Income and expenses for the last 12 months, with your monthly budget of \(Money.format(monthlyBudget))"
                            : "Income and expenses for the last 12 months")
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

/// INCLUDE GIVING, with a switch, at the bottom of the home pages that count money.
/// Off: incomes without the share set aside for giving, and no gifts among the expenses.
/// One setting for all the pages (`Preferences.homeIncludesGivingKey`).
struct IncludeGivingSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn.animation(.easeInOut(duration: 0.3))) {
            Text("Include giving".uppercased())
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .foregroundStyle(Theme.ink.opacity(0.7))
        }
        .toggleStyle(.switch)
        .tint(Theme.slate)
        .fixedSize()
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityHint("Off leaves out what is set aside for giving and what you have given")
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
                left: GaugeSide(title: "Spent", value: Money.format(expenses), color: Theme.expenseText),
                right: GaugeSide(title: "Income", value: Money.format(income), color: Theme.incomeText)
            ) {
                ArcGauge(fraction: fraction, progressColor: Theme.expenseArc, remainderColor: Theme.incomeArc) {
                    AddCircleButton(action: onAdd)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Spent \(Money.format(expenses)), income \(Money.format(income))")

            IncludeGivingSwitch(isOn: $includeGiving)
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
    /// The sub-category slices of a top-level slice that has sub-categories.
    var breakdown: (CategorySlice) -> [CategorySlice]

    /// The category opened to show its sub-categories.
    @State private var opened: CategorySlice?
    /// A tapped slice, shown with its name and share; the others are dimmed.
    @State private var highlightedID: String?

    private let legendHeight: CGFloat = 160

    private var shown: [CategorySlice] { opened.map(breakdown) ?? slices }
    private var total: Int { shown.reduce(0) { $0 + $1.amountMinor } }

    var body: some View {
        let items = shown

        VStack(spacing: 0) {
            MonthTitle(month: $month)
                .homeTitleRow()

            GeometryReader { geo in
                // The pie grows to fill the space above the list (up to `Size.pieMax`).
                let pieSize = max(min(geo.size.width - 2 * 56, geo.size.height - legendHeight - 28 - 2 * Spacing.l, Size.pieMax), 140)
                VStack(spacing: Spacing.l) {
                    header(items)
                        .frame(height: 28)

                    // The pie for "all" and for each opened category has its own identity, so changing
                    // between them swipes the old pie up and fades the new one in.
                    ZStack {
                        Group {
                            if items.isEmpty {
                                emptyPie
                            } else {
                                pie(items)
                            }
                }
                .id(opened?.id ?? "all")
                .transition(.pieSwap)
            }
            .frame(width: pieSize, height: pieSize)

            ZStack(alignment: .top) {
                legend(items)
                    .id(opened?.id ?? "all")
                    .transition(.legendSwap)
            }
            .frame(height: legendHeight, alignment: .top)
            .padding(.horizontal, 22)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            IncludeGivingSwitch(isOn: $includeGiving)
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
                Text("\(Money.format(highlighted.amountMinor)) · \(percent(highlighted))")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(opened == nil ? "TOTAL \(Money.format(total))" : Money.format(total))
                    .tracking(opened == nil ? Tracking.caps : 0)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline.monospacedDigit())
        .padding(.horizontal, Spacing.screen)
    }

    private func pie(_ items: [CategorySlice]) -> some View {
        Chart(items) { slice in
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
                            select(slice)
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) { highlightedID = nil }
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(items.map { "\($0.name) \(Money.format($0.amountMinor))" }.joined(separator: ", "))
    }

    private var emptyPie: some View {
        ZStack {
            Circle().fill(Theme.beige)
            Text(opened.map { "NO \($0.name.uppercased())\nTHIS MONTH" } ?? "NO EXPENSES\nTHIS MONTH")
                .multilineTextAlignment(.center)
                .font(.system(size: 16))
                .foregroundStyle(Theme.ink)
                .padding(24)
        }
    }

    /// Every slice, two per row. Scrolls when there are too many to fit.
    private func legend(_ items: [CategorySlice]) -> some View {
        let grid = LazyVGrid(columns: [GridItem(.flexible(), spacing: 20, alignment: .top),
                                       GridItem(.flexible(), alignment: .top)],
                             alignment: .leading, spacing: 6) {
            ForEach(items) { slice in
                Button {
                    select(slice)
                } label: {
                    legendRow(slice)
                }
                .buttonStyle(.plain)
            }
        }
        return ViewThatFits(in: .vertical) {
            grid
            ScrollView { grid }
                .scrollIndicators(.visible)
        }
    }

    private func legendRow(_ slice: CategorySlice) -> some View {
        let canOpen = opened == nil && slice.hasChildren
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

    /// A category with sub-categories opens them; any other slice is highlighted (tap again to clear).
    private func select(_ slice: CategorySlice) {
        if opened == nil && slice.hasChildren {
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
        guard hypot(dx, dy) <= min(size.width, size.height) / 2, total > 0 else { return nil }
        var angle = atan2(dx, -dy)
        if angle < 0 { angle += 2 * .pi }
        let target = angle / (2 * .pi) * Double(total)
        var running = 0.0
        for slice in items {
            running += Double(slice.amountMinor)
            if target <= running { return slice }
        }
        return items.last
    }

    private func percent(_ slice: CategorySlice) -> String {
        (Double(slice.amountMinor) / Double(max(total, 1))).formatted(.percent.precision(.fractionLength(0)))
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
        case .allTime: return "Left to give"
        case .year(let year) where year >= YearPicker.currentYear: return "Left from this year"
        case .year(let year): return "Left from \(String(year))"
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
                left: GaugeSide(title: "Given", value: Money.format(summary.given), color: Theme.expenseText),
                right: GaugeSide(title: "Set aside", value: Money.format(summary.setAside), color: Theme.incomeText)
            ) {
                ArcGauge(fraction: Double(summary.given) / Double(max(summary.setAside, 1)),
                         progressColor: Theme.expenseArc,
                         remainderColor: Theme.incomeArc) {
                    AddCircleButton(accessibilityText: "Add a gift", action: onAdd)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(choice.title): given \(Money.format(summary.given)), put in the bucket \(Money.format(summary.setAside))")
        }
    }
}
