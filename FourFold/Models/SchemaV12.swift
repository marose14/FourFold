import Foundation
import SwiftData

/// Version 12 of the database, frozen (version 11 plus work time tracking):
/// an exact copy of the models as they were, so SwiftData can recognise a version 12 store and upgrade it.
/// Do not change this file. The models from version 11 were not changed, so they are used from there.
enum SchemaV12: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(12, 0, 0) }

    static var models: [any PersistentModel.Type] {
        SchemaV11.models + [WorkPay.self, ShiftType.self, WorkShift.self]
    }

    @Model
    final class WorkPay {
        var id: UUID = UUID()
        var hourlyMinor: Int = 0
        var closingMinor: Int = 0
        var overtimeMinor: Int? = nil
        var overtimeAfterMinutes: Int = 0
        var createdAt: Date = Date()

        init() {}
    }

    @Model
    final class ShiftType {
        var id: UUID = UUID()
        var name: String = ""
        var colorHex: String = "9BAA92"
        var hourlyMinor: Int? = nil
        var hasClosing: Bool = false
        var createdAt: Date = Date()

        init() {}
    }

    @Model
    final class WorkShift {
        var id: UUID = UUID()
        var start: Date = Date()
        var end: Date = Date()
        var typeID: UUID? = nil
        var hasClosing: Bool = false
        var hourlyMinor: Int = 0
        var closingMinor: Int = 0
        var overtimeMinor: Int? = nil
        var overtimeAfterMinutes: Int = 0
        var createdAt: Date = Date()

        init() {}
    }
}
