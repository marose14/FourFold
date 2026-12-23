import SwiftUI

/// Page title that shows a month and lets you change it:
/// ‹ › step one month back or forward, tapping the name opens a month and year wheel.
/// Shows "THIS MONTH" for the current month. Future months can't be picked.
struct MonthTitle: View {
    /// First day of the month shown.
    @Binding var month: Date

    private var isCurrent: Bool { month >= Stats.month(containing: .now).start }

    var body: some View {
        StepperTitle(title: isCurrent ? L("This month") : month.text(.dateTime.month(.wide).year()),
                     spokenTitle: month.text(.dateTime.month(.wide).year()),
                     unit: L("month"),
                     canGoForward: !isCurrent,
                     pickerHeight: 320) { by in
            month = MonthYearPicker.clamped(Calendar.current.date(byAdding: .month, value: by, to: month) ?? month)
        } picker: {
            MonthYearPicker(month: $month)
        }
    }
}

/// A year, or one of the choices that come after "This year": the last 12 months or all years together.
enum YearChoice: Hashable {
    case year(Int)
    case last12Months
    case allTime

    static var thisYear: YearChoice { .year(YearPicker.currentYear) }

    /// "This year", "2025", "Last 12 months" or "All time".
    var title: String {
        switch self {
        case .last12Months: return L("Last 12 months")
        case .allTime: return L("All time")
        case .year(let year): return year >= YearPicker.currentYear ? L("This year") : String(year)
        }
    }

    /// The months along the bottom of a chart: a year always shows January to December, also the months still to come.
    func chartMonths(for points: [MonthPoint]) -> [Date] {
        if case .year(let year) = self { return Stats.monthStarts(inYear: year) }
        return points.map(\.monthStart)
    }

    /// The year picked, when nothing came in or went out in it.
    func emptyYear(_ points: [MonthPoint]) -> String? {
        guard case .year(let year) = self, points.allSatisfy({ $0.income == 0 && $0.expenses == 0 }) else { return nil }
        return String(year)
    }

    /// One step back or forward: … 2025 ‹ This year › `newest` ("All time" or "Last 12 months").
    func stepped(by amount: Int, newest: YearChoice) -> YearChoice {
        switch self {
        case .allTime, .last12Months:
            return amount < 0 ? .thisYear : newest
        case .year(let year):
            let next = year + amount
            return next > YearPicker.currentYear ? newest : .year(next)
        }
    }
}

/// Page title that shows a year and lets you change it, like `MonthTitle`.
/// The years run up to "This year", and one more step forward gives `newest`.
struct YearTitle: View {
    @Binding var choice: YearChoice
    /// "All time" or "Last 12 months".
    var newest = YearChoice.allTime

    var body: some View {
        StepperTitle(title: choice.title,
                     spokenTitle: choice.title,
                     unit: L("year"),
                     canGoForward: choice != newest,
                     pickerHeight: 300) { by in
            choice = choice.stepped(by: by, newest: newest)
        } picker: {
            YearPicker(choice: $choice, newest: newest)
        }
    }
}

/// The shared look of `MonthTitle` and `YearTitle`: ‹ TITLE ˅ ›.
/// The arrows step back and forward; tapping the title opens `picker` in a sheet.
struct StepperTitle<Picker: View>: View {
    let title: String
    /// What VoiceOver reads for the title, e.g. "November 2026".
    let spokenTitle: String
    /// "month" or "year", for the arrow buttons' VoiceOver labels.
    let unit: String
    let canGoForward: Bool
    let pickerHeight: CGFloat
    /// Called with -1 or +1.
    var step: (Int) -> Void
    @ViewBuilder var picker: () -> Picker

    @State private var picking = false

    var body: some View {
        HStack(spacing: 0) {
            stepButton(symbol: "chevron.left", by: -1, label: L("Previous \(unit)"))

            Button {
                picking = true
            } label: {
                HStack(spacing: 6) {
                    Text(title.uppercased())
                        .font(AppFont.pageTitle)
                        .tracking(Tracking.caps)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Image(systemName: "chevron.down")
                        .font(AppFont.icon(12, weight: .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.55))
                }
                .foregroundStyle(Theme.ink)
                .frame(minHeight: Size.tapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spokenTitle)
            .accessibilityHint("Pick a \(unit)")

            stepButton(symbol: "chevron.right", by: 1, label: L("Next \(unit)"))
                .disabled(!canGoForward)
                .opacity(canGoForward ? 1 : 0.2)
        }
        .sheet(isPresented: $picking) {
            picker()
                .presentationDetents([.height(pickerHeight)])
        }
    }

    private func stepButton(symbol: String, by amount: Int, label: String) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { step(amount) }
        } label: {
            Image(systemName: symbol)
                .font(AppFont.icon(17, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: 36, height: Size.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A year wheel, ending with "All time" or "Last 12 months".
struct YearPicker: View {
    @Binding var choice: YearChoice
    let newest: YearChoice
    @Environment(\.dismiss) private var dismiss
    @State private var picked: YearChoice

    static var currentYear: Int { Calendar.current.component(.year, from: .now) }
    /// How many years back you can go.
    private static let yearsBack = 10

    /// What the page shows when you haven't picked anything; the button at the top left goes there.
    private var standard: YearChoice { newest == .last12Months ? newest : .thisYear }

    init(choice: Binding<YearChoice>, newest: YearChoice = .allTime) {
        _choice = choice
        self.newest = newest
        _picked = State(initialValue: choice.wrappedValue)
    }

    private var firstYear: Int {
        if case .year(let year) = picked { return min(year, Self.currentYear - Self.yearsBack) }
        return Self.currentYear - Self.yearsBack
    }

    var body: some View {
        NavigationStack {
            Picker("Year", selection: $picked) {
                ForEach(firstYear...Self.currentYear, id: \.self) { year in
                    Text(String(year)).tag(YearChoice.year(year))
                }
                Text(newest.title).tag(newest)
            }
            .pickerStyle(.wheel)
            .padding(.horizontal, Spacing.m)
            .navigationTitle("Choose year")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(standard.title) {
                        choice = standard
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        choice = picked
                        dismiss()
                    }
                }
            }
        }
    }
}

/// A month wheel and a year wheel side by side.
struct MonthYearPicker: View {
    @Binding var month: Date
    @Environment(\.dismiss) private var dismiss

    @State private var monthNumber: Int
    @State private var year: Int

    private static var calendar: Calendar { .current }
    private static var currentYear: Int { calendar.component(.year, from: .now) }
    /// How many years back you can go.
    private static let yearsBack = 10

    init(month: Binding<Date>) {
        _month = month
        let parts = Self.calendar.dateComponents([.year, .month], from: month.wrappedValue)
        _monthNumber = State(initialValue: parts.month ?? 1)
        _year = State(initialValue: parts.year ?? Self.currentYear)
    }

    /// The first day of `date`'s month, but never later than the current month.
    static func clamped(_ date: Date) -> Date {
        min(Stats.month(containing: date).start, Stats.month(containing: .now).start)
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                Picker("Month", selection: $monthNumber) {
                    ForEach(1...12, id: \.self) { number in
                        Text(LanguageSetting.shared.calendar.standaloneMonthSymbols[number - 1].capitalized).tag(number)
                    }
                }
                Picker("Year", selection: $year) {
                    ForEach((Self.currentYear - Self.yearsBack)...Self.currentYear, id: \.self) { year in
                        Text(String(year)).tag(year)
                    }
                }
                .frame(width: 120)
            }
            .pickerStyle(.wheel)
            .padding(.horizontal, Spacing.m)
            .navigationTitle("Choose month")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("This month") {
                        month = Stats.month(containing: .now).start
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let picked = Self.calendar.date(from: DateComponents(year: year, month: monthNumber, day: 1)) ?? month
                        month = Self.clamped(picked)
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    struct Wrapper: View {
        @State private var month = Stats.month(containing: .now).start
        @State private var year = YearChoice.thisYear
        var body: some View {
            VStack {
                MonthTitle(month: $month)
                YearTitle(choice: $year)
            }
        }
    }
    return Wrapper()
}
