import Foundation

/// How often a recurring bill comes, e.g. every month, every 3 months or once a year.
/// Counted from the bill's starting date.
struct BillFrequency: Hashable {
    enum Unit: String, CaseIterable, Identifiable {
        case day, week, month, year

        var id: String { rawValue }

        /// "month" / "months", after a number.
        func title(count: Int) -> String {
            switch self {
            case .day: return count == 1 ? L("day") : L("days")
            case .week: return count == 1 ? L("week") : L("weeks")
            case .month: return count == 1 ? L("month") : L("months")
            case .year: return count == 1 ? L("year") : L("years")
            }
        }
    }

    var count: Int
    var unit: Unit

    static let monthly = BillFrequency(count: 1, unit: .month)

    /// The ones to pick straight from the menu. Anything else is made with "Custom".
    static let presets = [
        BillFrequency(count: 1, unit: .week), BillFrequency(count: 2, unit: .week),
        monthly, BillFrequency(count: 3, unit: .month), BillFrequency(count: 6, unit: .month),
        BillFrequency(count: 1, unit: .year),
    ]

    /// The numbers "Custom" goes up to.
    static let counts = 1...99

    /// Can come more than once in a month, so one month doesn't point to one payment.
    var isWithinMonth: Bool { unit == .day || unit == .week }

    /// "Every month", "Every 3 months".
    var title: String {
        switch unit {
        case .day: return count == 1 ? L("Every day") : L("Every \(count) days")
        case .week: return count == 1 ? L("Every week") : L("Every \(count) weeks")
        case .month: return count == 1 ? L("Every month") : L("Every \(count) months")
        case .year: return count == 1 ? L("Every year") : L("Every \(count) years")
        }
    }

    /// With the day it falls on: "Every 3 months on the 14th", "Every year on 14 December", "Every week on Monday".
    func title(from start: Date) -> String {
        switch unit {
        case .day:
            return title
        case .week:
            let day = start.text(.dateTime.weekday(.wide))
            return count == 1 ? L("Every week on \(day)") : L("Every \(count) weeks on \(day)")
        case .month:
            let day = Self.ordinalDay(start)
            return count == 1 ? L("Every month on the \(day)") : L("Every \(count) months on the \(day)")
        case .year:
            let day = start.text(.dateTime.day().month(.wide))
            return count == 1 ? L("Every year on \(day)") : L("Every \(count) years on \(day)")
        }
    }

    /// "1st", "14th", "22nd" (Norwegian: "1.", "14."): the day of the month of `date`.
    private static func ordinalDay(_ date: Date) -> String {
        let formatter = NumberFormatter()
        formatter.locale = LanguageSetting.shared.locale
        formatter.numberStyle = .ordinal
        let day = Calendar.current.component(.day, from: date)
        return formatter.string(from: day as NSNumber) ?? "\(day)"
    }

    // MARK: Dates

    /// The date `index` times after `start` (0 is `start` itself). Always counted from the start,
    /// so the 31st is the last day of shorter months and the 31st again after them.
    private func date(_ index: Int, from start: Date) -> Date? {
        let steps = index * max(count, 1)
        let calendar = Calendar.current
        switch unit {
        case .day: return calendar.date(byAdding: .day, value: steps, to: start)
        case .week: return calendar.date(byAdding: .day, value: steps * 7, to: start)
        case .month: return calendar.date(byAdding: .month, value: steps, to: start)
        case .year: return calendar.date(byAdding: .year, value: steps, to: start)
        }
    }

    /// The dates on or after `from`, one after another, starting no earlier than `start`.
    func dates(startingAt start: Date, from: Date) -> AnySequence<Date> {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: start), from = calendar.startOfDay(for: from)
        // Go straight to just before `from` instead of counting all the way from the start.
        let passed = calendar.dateComponents([unit == .year ? .year : unit == .month ? .month : .day], from: start, to: from)
        let steps = passed.year ?? passed.month ?? (passed.day ?? 0) / (unit == .week ? 7 : 1)
        let first = max(0, steps / max(count, 1) - 1)
        return AnySequence(sequence(state: first) { index -> Date? in
            defer { index += 1 }
            return date(index, from: start).map { calendar.startOfDay(for: $0) }
        }.lazy.drop { $0 < from })
    }
}
