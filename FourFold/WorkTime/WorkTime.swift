import Foundation

/// What a shift is paid by.
struct PayRates: Equatable {
    var hourlyMinor = 0
    var closingMinor = 0
    /// Per hour of overtime, on top of the hourly pay. nil: no overtime.
    var overtimeMinor: Int? = nil
    var overtimeAfterMinutes = 0
}

/// What a shift comes to, part by part. Each part is rounded to a whole øre, so the parts always add up to the total.
struct ShiftPay: Equatable {
    /// The whole shift, and how much of it is overtime.
    let minutes: Int
    let overtimeMinutes: Int
    /// The hourly pay for the whole shift, and what is added to it for the overtime and for closing.
    let hourlyMinor: Int
    let overtimeMinor: Int
    let closingMinor: Int

    var totalMinor: Int { hourlyMinor + overtimeMinor + closingMinor }

    init(minutes: Int, hasClosing: Bool, rates: PayRates) {
        self.minutes = max(minutes, 0)
        overtimeMinutes = rates.overtimeMinor == nil ? 0 : max(self.minutes - rates.overtimeAfterMinutes, 0)
        hourlyMinor = Self.earned(self.minutes, rates.hourlyMinor)
        overtimeMinor = Self.earned(overtimeMinutes, rates.overtimeMinor ?? 0)
        closingMinor = hasClosing ? rates.closingMinor : 0
    }

    /// Counted in real time, so a night when the clocks change is an hour shorter or longer.
    init(from start: Date, to end: Date, hasClosing: Bool, rates: PayRates) {
        self.init(minutes: Int((end.timeIntervalSince(start) / 60).rounded()), hasClosing: hasClosing, rates: rates)
    }

    private static func earned(_ minutes: Int, _ hourlyMinor: Int) -> Int { (minutes * hourlyMinor + 30) / 60 }
}

enum WorkTime {
    private static var calendar: Calendar { Calendar.current }

    // MARK: Settings

    /// Whether start and end times go in steps of 15 minutes (a switch on the page behind the gear). Off: to the minute.
    static let roundsKey = "workTimeRoundsToQuarter"
    static var rounds: Bool { UserDefaults.standard.object(forKey: roundsKey) as? Bool ?? true }
    static let quarter = 15

    // MARK: Times

    /// A shift on `day` from one time of day to another. An end earlier than the start is on the next day.
    static func times(on day: Date, from start: Date, to end: Date) -> (start: Date, end: Date) {
        let first = time(of: start, on: day)
        let last = time(of: end, on: day)
        guard last < first, let next = calendar.date(byAdding: .day, value: 1, to: day) else { return (first, last) }
        return (first, time(of: end, on: next))
    }

    private static func time(of time: Date, on day: Date) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    static func isOnQuarter(_ time: Date) -> Bool { calendar.component(.minute, from: time) % quarter == 0 }

    /// The nearest quarter of an hour on the same day (so 23:55 is 23:45).
    static func roundedToQuarter(_ time: Date) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let rounded = min((minutes + quarter / 2) / quarter * quarter, 24 * 60 - quarter)
        return calendar.date(bySettingHour: rounded / 60, minute: rounded % 60, second: 0, of: time) ?? time
    }

    /// The times a new shift starts with: those of the last one of its type, else 09:00 to 17:00.
    static func suggestedTimes(for type: ShiftType, on day: Date, shifts: [WorkShift],
                               rounded: Bool = rounds) -> (start: Date, end: Date) {
        let last = shifts.filter { $0.typeID == type.id }.max { $0.start < $1.start }
        let start = last?.start ?? calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        let end = last?.end ?? calendar.date(bySettingHour: 17, minute: 0, second: 0, of: day) ?? day
        return times(on: day, from: rounded ? roundedToQuarter(start) : start, to: rounded ? roundedToQuarter(end) : end)
    }

    // MARK: Shifts

    /// The shifts that start in the month containing `date`.
    static func shifts(_ shifts: [WorkShift], inMonthOf date: Date) -> [WorkShift] {
        shifts.filter { calendar.isDate($0.start, equalTo: date, toGranularity: .month) }
    }

    static func shifts(_ shifts: [WorkShift], on day: Date) -> [WorkShift] {
        shifts.filter { calendar.isDate($0.start, inSameDayAs: day) }
    }

    /// The name of a shift: its type's. One without a type, or whose type is deleted, is just a "Shift".
    static func name(of shift: WorkShift, types: [ShiftType]) -> String {
        shift.type(in: types)?.name ?? L("Shift")
    }

    /// When the shifts of a month are paid: the 12th of the month after.
    static func payday(forMonthOf date: Date) -> Date {
        let month = calendar.dateInterval(of: .month, for: date)?.start ?? date
        return calendar.date(byAdding: DateComponents(month: 1, day: 11), to: month) ?? date
    }

    // MARK: Icons

    /// The icons a shift type can have: some for the time of day and the workplace, then those for categories.
    static let symbols = ["clock.fill", "sunrise.fill", "sun.max.fill", "sunset.fill", "moon.fill", "storefront.fill"] + Theme.categorySymbols

    /// The icon chosen for the type. Without one: a moon when you close, else a clock.
    static func symbol(for type: ShiftType?, hasClosing: Bool) -> String {
        type?.symbol ?? (hasClosing ? "moon.fill" : "clock.fill")
    }

    // MARK: Text

    /// "7 h 30 min", "8 h" or "45 min".
    static func text(minutes: Int) -> String {
        let (hours, rest) = (minutes / 60, minutes % 60)
        if rest == 0 { return L("\(hours) h") }
        return hours == 0 ? L("\(rest) min") : L("\(hours) h \(rest) min")
    }

    /// "09:00 – 17:00", as the phone writes the time.
    static func text(from start: Date, to end: Date) -> String {
        "\(start.text(.dateTime.hour().minute())) – \(end.text(.dateTime.hour().minute()))"
    }

    /// An amount with øre only when there are some: "kr 200", but "kr 213,45". It stays together on one line.
    static func money(_ minor: Int) -> String {
        Money.format(minor, decimals: minor % 100 != 0).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Hours as typed ("7,5") in minutes. nil when it isn't a number.
    static func minutes(fromHours text: String) -> Int? {
        Money.parse(text).map { Int((Double($0) * 60 / 100).rounded()) }
    }

    /// Minutes as hours to edit: "7,5".
    static func hoursText(_ minutes: Int) -> String { Money.editableString(Int((Double(minutes) * 100 / 60).rounded())) }
}
