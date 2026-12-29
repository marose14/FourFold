import Foundation
import SwiftData

/// Version 15 (current): adds `Account.isOwedToMe`, and `MoneyTransaction.owedMinor` / `repaysRaw`
/// (money you paid for others and get back, see `Owed`).
/// Version 14 (frozen in `SchemaV14.swift`): adds `ShiftType.sortOrder` (the order you put your shift types in).
/// Version 13 (frozen in `SchemaV13.swift`): adds `ShiftType.symbol` (the icon of a shift type).
/// Version 12 (frozen in `SchemaV12.swift`): adds `WorkPay`, `ShiftType` and `WorkShift` (work time tracking, in the `WorkTime` folder).
/// Version 11 (frozen in `SchemaV11.swift`): adds how often a `RecurringBill` comes (`everyCount`, `everyUnitRaw`, `scheduleSetAt`).
/// Version 10 (frozen in `SchemaV10.swift`): adds `Receipt`, a picture or PDF kept with a transaction.
/// Version 9 (frozen in `SchemaV9.swift`): adds `MortgageGroup.incomeCategoryIDsRaw` (income that counts against a mortgage, e.g. rent received).
/// Version 8 (frozen in `SchemaV8.swift`): adds `MortgageGroup` (a loan account and its interest category, shown together).
/// Version 7 (frozen in `SchemaV7.swift`): adds `RecurringBill.toAccountID` (recurring transfers).
/// Version 6 (frozen in `SchemaV6.swift`): adds `RecurringBill.monthPricesRaw` (a planned price for single months).
/// Version 5 (frozen in `SchemaV5.swift`): adds `RecurringBill`, and `MoneyTransaction.billID` / `billDueDate`
/// (which bill and which month a payment was for).
/// Version 4 (frozen in `SchemaV4.swift`): adds `CategorySplit`, so one transaction can be divided across categories.
/// Version 3 (frozen in `SchemaV3.swift`): adds `MoneyTransaction.isChecked` / `isCheckedOnToAccount`.
/// Version 2 (frozen in `SchemaV2.swift`): adds `Budget.isArchived`.
/// Version 1 (frozen in `SchemaV1.swift`): accounts, categories, transactions, budgets.
/// The giving bucket has no table of its own: it is worked out from transactions
/// (`MoneyTransaction.givePercent` and `MoneyCategory.isGiving`; see `Giving`).
///
/// When you change the models again: copy the live model classes, frozen, into a new
/// `SchemaV15.swift` (nested, like `SchemaV11.swift`), add `SchemaV16` pointing to the live classes
/// here, and add a stage from V15 to V16 to `FourFoldMigrationPlan`.
enum SchemaV15: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(15, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Account.self, MoneyCategory.self, MoneyTransaction.self, CategorySplit.self, Budget.self,
         RecurringBill.self, MortgageGroup.self, Receipt.self,
         WorkPay.self, ShiftType.self, WorkShift.self]
    }
}

enum FourFoldMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self, SchemaV8.self, SchemaV9.self,
         SchemaV10.self, SchemaV11.self, SchemaV12.self, SchemaV13.self, SchemaV14.self, SchemaV15.self]
    }
    static var stages: [MigrationStage] { [v1ToV2, v2ToV3, v3ToV4, v4ToV5, v5ToV6, v6ToV7, v7ToV8, v8ToV9, v9ToV10, v10ToV11, v11ToV12, v12ToV13, v13ToV14, v14ToV15] }

    /// Only adds a field with a default value (budgets start as not archived).
    static let v1ToV2 = MigrationStage.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
    /// Only adds fields with default values (transactions start as not checked).
    static let v2ToV3 = MigrationStage.lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self)
    /// Only adds a new table and its relationships (existing transactions have no splits).
    static let v3ToV4 = MigrationStage.lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self)
    /// Only adds a new table and optional fields (existing transactions belong to no bill).
    static let v4ToV5 = MigrationStage.lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self)
    /// Only adds a field with a default value (no month has a planned price yet).
    static let v5ToV6 = MigrationStage.lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self)
    /// Only adds an optional field (existing bills are not transfers).
    static let v6ToV7 = MigrationStage.lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self)
    /// Only adds a new table (no mortgage groups yet).
    static let v7ToV8 = MigrationStage.lightweight(fromVersion: SchemaV7.self, toVersion: SchemaV8.self)
    /// Only adds a field with a default value (no income counted against a mortgage yet).
    static let v8ToV9 = MigrationStage.lightweight(fromVersion: SchemaV8.self, toVersion: SchemaV9.self)
    /// Only adds a new table and its relationship (existing transactions have no receipt).
    static let v9ToV10 = MigrationStage.lightweight(fromVersion: SchemaV9.self, toVersion: SchemaV10.self)
    /// Only adds fields with default values (existing bills come every month).
    static let v10ToV11 = MigrationStage.lightweight(fromVersion: SchemaV10.self, toVersion: SchemaV11.self)
    /// Only adds new tables (no work time tracked yet).
    static let v11ToV12 = MigrationStage.lightweight(fromVersion: SchemaV11.self, toVersion: SchemaV12.self)
    /// Only adds an optional field (existing shift types keep the icon they had).
    static let v12ToV13 = MigrationStage.lightweight(fromVersion: SchemaV12.self, toVersion: SchemaV13.self)
    /// Only adds a field with a default value (existing shift types stay in the order they were made).
    static let v13ToV14 = MigrationStage.lightweight(fromVersion: SchemaV13.self, toVersion: SchemaV14.self)
    /// Only adds fields with default values (nothing is owed to you yet).
    static let v14ToV15 = MigrationStage.lightweight(fromVersion: SchemaV14.self, toVersion: SchemaV15.self)
}

enum Persistence {
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV15.self)
        // `groupContainer: .none` keeps the database in the app's own folder. Without it, SwiftData moves to the app group
        // (which is only for `SharedReceipts`) and starts with an empty database there.
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, groupContainer: .none)
        do {
            return try ModelContainer(for: schema,
                                      migrationPlan: FourFoldMigrationPlan.self,
                                      configurations: [configuration])
        } catch {
            fatalError("Could not open the database: \(error)")
        }
    }

    /// In-memory container with sample data, for SwiftUI previews.
    @MainActor
    static var preview: ModelContainer = {
        let container = makeContainer(inMemory: true)
        SeedData.insertDefaults(into: container.mainContext)
        SeedData.insertSampleData(into: container.mainContext)
        return container
    }()
}
