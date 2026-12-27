import Foundation
import SwiftData

/// Version 13 of the database, frozen (version 12 plus the icon of a shift type):
/// an exact copy of the models as they were, so SwiftData can recognise a version 13 store and upgrade it.
/// Do not change this file. The models from versions 11 and 12 that were not changed are used from there.
enum SchemaV13: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(13, 0, 0) }

    static var models: [any PersistentModel.Type] {
        SchemaV11.models + [SchemaV12.WorkPay.self, ShiftType.self, SchemaV12.WorkShift.self]
    }

    @Model
    final class ShiftType {
        var id: UUID = UUID()
        var name: String = ""
        var colorHex: String = "9BAA92"
        var symbol: String? = nil
        var hourlyMinor: Int? = nil
        var hasClosing: Bool = false
        var createdAt: Date = Date()

        init() {}
    }
}
