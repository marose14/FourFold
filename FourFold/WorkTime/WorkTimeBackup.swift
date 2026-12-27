import Foundation
import SwiftData

/// The work time part of a backup (see `BackupFile`).
struct WorkTimeBackup: Codable {
    var pay: PayDTO?
    var types: [TypeDTO] = []
    var shifts: [ShiftDTO] = []

    struct PayDTO: Codable {
        var id: UUID
        var hourlyMinor: Int
        var closingMinor: Int
        var overtimeMinor: Int?
        var overtimeAfterMinutes: Int
        var createdAt: Date
    }

    struct TypeDTO: Codable {
        var id: UUID
        var name: String
        var colorHex: String
        var symbol: String?
        var hourlyMinor: Int?
        var hasClosing: Bool
        /// nil in backups from before they could be moved.
        var sortOrder: Int?
        var createdAt: Date
    }

    struct ShiftDTO: Codable {
        var id: UUID
        var start: Date
        var end: Date
        var typeID: UUID?
        var hasClosing: Bool
        var hourlyMinor: Int
        var closingMinor: Int
        var overtimeMinor: Int?
        var overtimeAfterMinutes: Int
        var createdAt: Date
    }

    /// nil when work time tracking isn't used.
    @MainActor
    static func make(from context: ModelContext) throws -> WorkTimeBackup? {
        let pay = try context.fetch(FetchDescriptor<WorkPay>()).first
        let types = try context.fetch(FetchDescriptor<ShiftType>(sortBy: ShiftType.inOrder))
        let shifts = try context.fetch(FetchDescriptor<WorkShift>(sortBy: [SortDescriptor(\.start)]))
        guard pay != nil || !types.isEmpty || !shifts.isEmpty else { return nil }
        return WorkTimeBackup(
            pay: pay.map {
                PayDTO(id: $0.id, hourlyMinor: $0.hourlyMinor, closingMinor: $0.closingMinor, overtimeMinor: $0.overtimeMinor,
                       overtimeAfterMinutes: $0.overtimeAfterMinutes, createdAt: $0.createdAt)
            },
            types: types.map {
                TypeDTO(id: $0.id, name: $0.name, colorHex: $0.colorHex, symbol: $0.symbol, hourlyMinor: $0.hourlyMinor,
                        hasClosing: $0.hasClosing, sortOrder: $0.sortOrder, createdAt: $0.createdAt)
            },
            shifts: shifts.map {
                ShiftDTO(id: $0.id, start: $0.start, end: $0.end, typeID: $0.typeID, hasClosing: $0.hasClosing,
                         hourlyMinor: $0.hourlyMinor, closingMinor: $0.closingMinor, overtimeMinor: $0.overtimeMinor,
                         overtimeAfterMinutes: $0.overtimeAfterMinutes, createdAt: $0.createdAt)
            })
    }

    /// Updates what has the same id and adds the rest. The caller saves.
    @MainActor
    func restore(into context: ModelContext) throws {
        let current = try context.fetch(FetchDescriptor<WorkPay>()).first
        // There is only one, so pay you have set up on this phone yourself is kept.
        if let pay, current == nil || current?.id == pay.id {
            let rates = PayRates(hourlyMinor: pay.hourlyMinor, closingMinor: pay.closingMinor,
                                 overtimeMinor: pay.overtimeMinor, overtimeAfterMinutes: pay.overtimeAfterMinutes)
            let target = current ?? WorkPay(rates: rates)
            if current == nil { context.insert(target) }
            target.id = pay.id
            target.rates = rates
            target.createdAt = pay.createdAt
        }

        let oldTypes = Dictionary(try context.fetch(FetchDescriptor<ShiftType>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for dto in types {
            let type = oldTypes[dto.id] ?? ShiftType(name: dto.name, colorHex: dto.colorHex)
            if oldTypes[dto.id] == nil { context.insert(type) }
            type.id = dto.id
            type.name = dto.name
            type.colorHex = dto.colorHex
            type.symbol = dto.symbol
            type.hourlyMinor = dto.hourlyMinor
            type.hasClosing = dto.hasClosing
            if let order = dto.sortOrder { type.sortOrder = order }
            type.createdAt = dto.createdAt
        }

        let oldShifts = Dictionary(try context.fetch(FetchDescriptor<WorkShift>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for dto in shifts {
            let rates = PayRates(hourlyMinor: dto.hourlyMinor, closingMinor: dto.closingMinor,
                                 overtimeMinor: dto.overtimeMinor, overtimeAfterMinutes: dto.overtimeAfterMinutes)
            let shift = oldShifts[dto.id] ?? WorkShift(start: dto.start, end: dto.end, rates: rates)
            if oldShifts[dto.id] == nil { context.insert(shift) }
            shift.id = dto.id
            shift.start = dto.start
            shift.end = dto.end
            shift.typeID = dto.typeID
            shift.hasClosing = dto.hasClosing
            shift.rates = rates
            shift.createdAt = dto.createdAt
        }
    }

    /// Takes away the pay, the shift types and the shifts. The caller saves.
    @MainActor
    static func deleteEverything(in context: ModelContext) throws {
        for s in try context.fetch(FetchDescriptor<WorkShift>()) { context.delete(s) }
        for t in try context.fetch(FetchDescriptor<ShiftType>()) { context.delete(t) }
        for p in try context.fetch(FetchDescriptor<WorkPay>()) { context.delete(p) }
    }
}
