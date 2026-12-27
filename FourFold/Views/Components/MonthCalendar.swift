import SwiftUI

/// A month of days, Monday (or the region's first weekday) first, to tap a day in. Swipe or use the arrows to
/// change the month. Days with something on them are filled with a colour; what the colours mean is said by `legend`.
struct MonthCalendar<Legend: View>: View {
    @Binding var month: Date
    @Binding var selectedDay: Date
    /// What is on a day. nil: nothing.
    let mark: (Date) -> MonthCalendarMark?
    @ViewBuilder let legend: () -> Legend

    /// The day of the month to select in every month you go to: the 31st becomes the 28th in February,
    /// and the 31st again in March. nil until the month is changed after tapping a day.
    @State private var dayToKeep: Int?

    private var calendar: Calendar { Calendar.current }

    init(month: Binding<Date>, selectedDay: Binding<Date>, mark: @escaping (Date) -> MonthCalendarMark?,
         @ViewBuilder legend: @escaping () -> Legend) {
        _month = month
        _selectedDay = selectedDay
        self.mark = mark
        self.legend = legend
    }

    var body: some View {
        VStack(spacing: Spacing.s) {
            HStack {
                Text(month.heading(.dateTime.month(.wide).year()))
                    .font(AppFont.body.weight(.semibold))
                Spacer()
                monthButton("chevron.left", label: L("Previous month"), by: -1)
                monthButton("chevron.right", label: L("Next month"), by: 1)
            }
            .padding(.horizontal, Spacing.xs)

            // Not a lazy grid: on iOS 17 it can come out a week too short, with the legend on top of the last days.
            VStack(spacing: Spacing.xs) {
                HStack(spacing: 0) {
                    ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(symbol.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.ink.opacity(0.35))
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(weeks.indices, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(Array(weeks[week].enumerated()), id: \.offset) { _, day in
                            if let day {
                                dayCell(day)
                            } else {
                                Color.clear.frame(height: 46)
                            }
                        }
                    }
                }
            }

            HStack(spacing: Spacing.m, content: legend)
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.6))
                .padding(.top, Spacing.xxs)
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            changeMonth(by: value.translation.width < 0 ? 1 : -1)
        })
    }

    private func monthButton(_ symbol: String, label: String, by step: Int) -> some View {
        Button { changeMonth(by: step) } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.slate)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func changeMonth(by step: Int) {
        guard let next = calendar.date(byAdding: .month, value: step, to: month) else { return }
        let wanted = dayToKeep ?? calendar.component(.day, from: selectedDay)
        dayToKeep = wanted
        let lastDay = calendar.range(of: .day, in: .month, for: next)?.count ?? wanted
        withAnimation(.easeInOut(duration: 0.2)) {
            month = next
            selectedDay = calendar.date(byAdding: .day, value: min(wanted, lastDay) - 1, to: next) ?? next
        }
    }

    private var weekdaySymbols: [String] {
        let symbols = LanguageSetting.shared.calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var leadingBlanks: Int {
        let weekday = calendar.component(.weekday, from: month)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    private var days: [Date] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    /// The days a week at a time, with nil for those before and after the month.
    private var weeks: [[Date?]] {
        let cells: [Date?] = Array(repeating: nil, count: leadingBlanks) + days
        return stride(from: 0, to: cells.count, by: 7).map { first in
            let week = Array(cells[first..<min(first + 7, cells.count)])
            return week + Array(repeating: nil, count: 7 - week.count)
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let mark = mark(day)
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
        let isToday = calendar.isDateInToday(day)

        return Button {
            selectedDay = day
            dayToKeep = nil
        } label: {
            ZStack {
                Circle()
                    .fill(isSelected ? Theme.slate : mark?.color ?? .clear)
                    .frame(width: 40, height: 40)
                if isSelected, let mark {
                    // Keep the day's colour visible around the selection.
                    Circle()
                        .strokeBorder(mark.color, lineWidth: 3)
                        .frame(width: 46, height: 46)
                }
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 17, weight: isToday || mark != nil ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .white : mark?.textColor ?? Theme.ink)
                    .underline(isToday && !isSelected)
                if let mark, mark.count > 1 {
                    Text("\(mark.count)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(Theme.ink, in: Circle())
                        .offset(x: 15, y: -15)
                }
            }
            .frame(height: 46)
            // The ring can be wider than a seventh of a small screen. It mustn't push the other days aside.
            .frame(minWidth: 0, maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mark?.accessibilityText ?? day.text(.dateTime.day().month(.wide)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// How a day with something on it looks in a `MonthCalendar`.
struct MonthCalendarMark {
    let color: Color
    /// The day's number, on that colour.
    var textColor: Color = Theme.ink
    /// Shown in the corner when there is more than one.
    var count = 1
    /// What VoiceOver says, with the date.
    let accessibilityText: String
}
