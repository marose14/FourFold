import Foundation
import SwiftData

// Work time tracking: what you earn for the shifts you work. It stands on its own beside the rest of the app:
// a shift never points to an account, a category or a transaction, and nothing there knows about shifts. Adding a
// month's pay as an income only opens the usual income page, filled in.
// Everything about it is in this folder. Amounts are in minor units (øre), like everywhere else.

/// What work is paid by: the usual hourly pay, the closing addition and overtime. There is only one of these,
/// made the first time the page is used.
@Model
final class WorkPay {
    var id: UUID = UUID()
    var hourlyMinor: Int = 0
    /// Added to a shift where you close. 0: none.
    var closingMinor: Int = 0
    /// Added to the hourly pay for each hour of overtime. nil: no overtime.
    var overtimeMinor: Int? = nil
    /// How long a shift can be before the rest of it is overtime.
    var overtimeAfterMinutes: Int = 0
    var createdAt: Date = Date()

    init(rates: PayRates) {
        self.id = UUID()
        self.createdAt = .now
        self.rates = rates
    }

    var rates: PayRates {
        get {
            PayRates(hourlyMinor: hourlyMinor, closingMinor: closingMinor,
                     overtimeMinor: overtimeMinor, overtimeAfterMinutes: overtimeAfterMinutes)
        }
        set {
            hourlyMinor = newValue.hourlyMinor
            closingMinor = newValue.closingMinor
            overtimeMinor = newValue.overtimeMinor
            overtimeAfterMinutes = newValue.overtimeAfterMinutes
        }
    }

    /// What a new shift of this type is paid by.
    func rates(for type: ShiftType) -> PayRates {
        var rates = rates
        if let hourly = type.hourlyMinor { rates.hourlyMinor = hourly }
        return rates
    }
}

/// A ready-made shift, e.g. "Saturday" or "Evening", so that only the hours are left to fill in.
@Model
final class ShiftType: Orderable {
    var id: UUID = UUID()
    var name: String = ""
    var colorHex: String = "9BAA92"
    /// The icon you chose. nil: a moon when it has the closing addition, else a clock (see `WorkTime.symbol`).
    var symbol: String? = nil
    /// Its own hourly pay. nil: the usual one, also when that changes later.
    var hourlyMinor: Int? = nil
    /// Its shifts start with the closing addition switched on.
    var hasClosing: Bool = false
    /// Its place among the types, which you change by dragging. Those with the same are in the order they were made.
    var sortOrder: Int = 0
    var createdAt: Date = Date()

    static let inOrder = [SortDescriptor(\ShiftType.sortOrder), SortDescriptor(\ShiftType.createdAt)]

    init(name: String, colorHex: String, symbol: String? = nil, hourlyMinor: Int? = nil, hasClosing: Bool = false,
         sortOrder: Int = 0) {
        self.id = UUID()
        self.name = name
        self.colorHex = colorHex
        self.symbol = symbol
        self.hourlyMinor = hourlyMinor
        self.hasClosing = hasClosing
        self.sortOrder = sortOrder
        self.createdAt = .now
    }
}

/// One shift you worked. It keeps the rates it was saved with, so a raise doesn't change what you earned before it.
///
/// The type is stored by id: deleting a type leaves its shifts, and their pay, as they are.
@Model
final class WorkShift {
    var id: UUID = UUID()
    var start: Date = Date()
    /// After `start`, and on the next day when the shift passes midnight.
    var end: Date = Date()
    /// Always set for new shifts. nil: one from before every shift had a type.
    var typeID: UUID? = nil
    /// Whether the closing addition was earned.
    var hasClosing: Bool = false
    var hourlyMinor: Int = 0
    /// The closing addition at the time, also when it wasn't earned.
    var closingMinor: Int = 0
    var overtimeMinor: Int? = nil
    var overtimeAfterMinutes: Int = 0
    var createdAt: Date = Date()

    init(start: Date, end: Date, typeID: UUID? = nil, hasClosing: Bool = false, rates: PayRates) {
        self.id = UUID()
        self.start = start
        self.end = end
        self.typeID = typeID
        self.hasClosing = hasClosing
        self.createdAt = .now
        self.rates = rates
    }

    var rates: PayRates {
        get {
            PayRates(hourlyMinor: hourlyMinor, closingMinor: closingMinor,
                     overtimeMinor: overtimeMinor, overtimeAfterMinutes: overtimeAfterMinutes)
        }
        set {
            hourlyMinor = newValue.hourlyMinor
            closingMinor = newValue.closingMinor
            overtimeMinor = newValue.overtimeMinor
            overtimeAfterMinutes = newValue.overtimeAfterMinutes
        }
    }

    var pay: ShiftPay { ShiftPay(from: start, to: end, hasClosing: hasClosing, rates: rates) }

    func type(in types: [ShiftType]) -> ShiftType? {
        typeID.flatMap { id in types.first { $0.id == id } }
    }
}
