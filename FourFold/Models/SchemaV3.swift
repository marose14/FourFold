import Foundation
import SwiftData

/// Version 3 of the database, frozen (version 2 plus `MoneyTransaction.isChecked` / `isCheckedOnToAccount`):
/// an exact copy of the models as they were, so SwiftData can recognise a version 3 store and upgrade it.
/// Do not change this file. (Only stored properties and relationships matter here; the live models in
/// `Models.swift` have the helpers.)
enum SchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Account.self, MoneyCategory.self, MoneyTransaction.self, Budget.self]
    }

    @Model
    final class Account {
        var id: UUID = UUID()
        var name: String = ""
        var typeRaw: String = "checking"
        var currencyCode: String = "NOK"
        var openingBalanceMinor: Int = 0
        var openingDate: Date = Date()
        var institution: String = ""
        var creditLimitMinor: Int? = nil
        var interestRate: Double? = nil
        var colorHex: String = "56656F"
        var includeInTotals: Bool = true
        var isArchived: Bool = false
        var sortOrder: Int = 0
        var notes: String = ""
        var createdAt: Date = Date()

        @Relationship(deleteRule: .cascade, inverse: \MoneyTransaction.account)
        var transactions: [MoneyTransaction]? = []

        @Relationship(deleteRule: .cascade, inverse: \MoneyTransaction.toAccount)
        var incomingTransfers: [MoneyTransaction]? = []

        init() {}
    }

    @Model
    final class MoneyCategory {
        var id: UUID = UUID()
        var name: String = ""
        var kindRaw: String = "expense"
        var symbol: String = "tag.fill"
        var colorHex: String = "CDB4B8"
        var isArchived: Bool = false
        var sortOrder: Int = 0
        var createdAt: Date = Date()
        var isGiving: Bool = false

        var parent: MoneyCategory?

        @Relationship(deleteRule: .cascade, inverse: \MoneyCategory.parent)
        var children: [MoneyCategory]? = []

        @Relationship(deleteRule: .nullify, inverse: \MoneyTransaction.category)
        var transactions: [MoneyTransaction]? = []

        @Relationship(deleteRule: .cascade, inverse: \Budget.category)
        var budgets: [Budget]? = []

        init() {}
    }

    @Model
    final class MoneyTransaction {
        var id: UUID = UUID()
        var date: Date = Date()
        var amountMinor: Int = 0
        var kindRaw: String = "expense"
        var payee: String = ""
        var note: String = ""
        var createdAt: Date = Date()
        var updatedAt: Date = Date()
        var givePercent: Double = 0
        var isChecked: Bool = false
        var isCheckedOnToAccount: Bool = false

        var account: Account?
        var toAccount: Account?
        var category: MoneyCategory?

        init() {}
    }

    @Model
    final class Budget {
        var id: UUID = UUID()
        var name: String = ""
        var amountMinor: Int = 0
        var periodRaw: String = "monthly"
        var startDate: Date = Date()
        var showOnHome: Bool = false
        var createdAt: Date = Date()
        var isArchived: Bool = false

        var category: MoneyCategory?

        init() {}
    }
}
