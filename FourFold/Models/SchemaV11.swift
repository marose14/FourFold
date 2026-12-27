import Foundation
import SwiftData

/// Version 11 of the database, frozen (version 10 plus how often a `RecurringBill` comes):
/// an exact copy of the models as they were, so SwiftData can recognise a version 11 store and upgrade it.
/// Do not change this file. (Only stored properties and relationships matter here; the live models in
/// `Models.swift` have the helpers.)
enum SchemaV11: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(11, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Account.self, MoneyCategory.self, MoneyTransaction.self, CategorySplit.self, Budget.self,
         RecurringBill.self, MortgageGroup.self, Receipt.self]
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

        @Relationship(deleteRule: .nullify, inverse: \CategorySplit.category)
        var splits: [CategorySplit]? = []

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
        var billID: UUID? = nil
        var billDueDate: Date? = nil

        var account: Account?
        var toAccount: Account?
        var category: MoneyCategory?

        @Relationship(deleteRule: .cascade, inverse: \CategorySplit.transaction)
        var splits: [CategorySplit]? = []

        @Relationship(deleteRule: .cascade, inverse: \Receipt.transaction)
        var receipt: Receipt? = nil

        init() {}
    }

    @Model
    final class CategorySplit {
        var id: UUID = UUID()
        var amountMinor: Int = 0
        var sortOrder: Int = 0

        var category: MoneyCategory?
        var transaction: MoneyTransaction?

        init() {}
    }

    @Model
    final class Receipt {
        var id: UUID = UUID()
        @Attribute(.externalStorage) var data: Data = Data()
        var kindRaw: String = "jpeg"
        var createdAt: Date = Date()

        var transaction: MoneyTransaction?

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

    @Model
    final class RecurringBill {
        var id: UUID = UUID()
        var name: String = ""
        var kindRaw: String = "expense"
        var amountMinor: Int? = nil
        var startDate: Date = Date()
        var everyCount: Int = 1
        var everyUnitRaw: String = "month"
        var scheduleSetAt: Date? = nil
        var accountID: UUID? = nil
        var toAccountID: UUID? = nil
        var categoryPartsRaw: String = ""
        var givePercent: Double = 0
        var note: String = ""
        var createdAt: Date = Date()
        var markedPaidRaw: String = ""
        var monthPricesRaw: String = ""

        init() {}
    }

    @Model
    final class MortgageGroup {
        var id: UUID = UUID()
        var name: String = ""
        var accountID: UUID? = nil
        var categoryID: UUID? = nil
        var createdAt: Date = Date()
        var incomeCategoryIDsRaw: String = ""

        init() {}
    }
}
