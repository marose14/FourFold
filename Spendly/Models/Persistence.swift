import Foundation
import SwiftData

/// Version 7 (current): adds `RecurringBill.toAccountID` (recurring transfers).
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
/// `SchemaV7.swift` (nested, like `SchemaV6.swift`), add `SchemaV8` pointing to the live classes
/// here, and add a stage from V7 to V8 to `SpendlyMigrationPlan`.
enum SchemaV7: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(7, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Account.self, MoneyCategory.self, MoneyTransaction.self, CategorySplit.self, Budget.self,
         RecurringBill.self]
    }
}

enum SpendlyMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self]
    }
    static var stages: [MigrationStage] { [v1ToV2, v2ToV3, v3ToV4, v4ToV5, v5ToV6, v6ToV7] }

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
}

enum Persistence {
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV7.self)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        do {
            return try ModelContainer(for: schema,
                                      migrationPlan: SpendlyMigrationPlan.self,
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
