import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Backup file format (JSON)
//
// A backup is one JSON file containing every record. Records reference each
// other by UUID, so a backup can be restored on another phone, merged into
// existing data, or edited by hand / with a script.
// Amounts are in minor units (øre): 12345 = kr 123,45.

struct BackupFile: Codable {
    static let currentVersion = 7

    var format: String = "fourfold-backup"
    /// 2 added the giving fields (`isGiving`, `givePercent`); 3 added `splits` on transactions;
    /// 4 added `bills` and the bill fields on transactions; 5 added `receipt` on transactions;
    /// 6 added `workTime`; 7 added money you get back (`isOwedToMe`, `owedMinor`, `repays`).
    /// Older backups still import (the newer fields are optional).
    var schemaVersion: Int = BackupFile.currentVersion
    var exportedAt: Date = Date()
    var accounts: [AccountDTO] = []
    var categories: [CategoryDTO] = []
    var transactions: [TransactionDTO] = []
    var budgets: [BudgetDTO] = []
    var bills: [BillDTO]? = nil
    /// Mortgage groups (a loan account + its interest category). Optional, so older files still import.
    var mortgages: [MortgageDTO]? = nil
    /// The usual share of an income to give. Optional, so older files still import.
    var givePercent: Double? = nil
    /// Work time tracking. nil when it isn't used.
    var workTime: WorkTimeBackup? = nil
}

struct AccountDTO: Codable {
    var id: UUID
    var name: String
    var type: String
    var currencyCode: String
    var openingBalanceMinor: Int
    var openingDate: Date
    var institution: String
    var creditLimitMinor: Int?
    var interestRate: Double?
    var colorHex: String
    var includeInTotals: Bool
    var isArchived: Bool
    var sortOrder: Int
    var notes: String
    var createdAt: Date
    /// Holds what you paid for others until you get it back.
    var isOwedToMe: Bool? = nil
}

struct CategoryDTO: Codable {
    var id: UUID
    var name: String
    var kind: String
    var symbol: String
    var colorHex: String
    var parentID: UUID?
    var isArchived: Bool
    var sortOrder: Int
    var createdAt: Date
    var isGiving: Bool? = nil
    /// Marked as a gift category (see `Preferences.isMarkedAsGift`); nil in backups from before that.
    var isGift: Bool? = nil
    /// A travel destination (see `Preferences.isTravel`).
    var isTravel: Bool? = nil
    /// An income category that gives nothing (see `Preferences.isMarkedAsNonGiving`); nil in backups from before that.
    var isNonGiving: Bool? = nil
}

struct TransactionDTO: Codable {
    var id: UUID
    var date: Date
    var amountMinor: Int
    var kind: String
    var accountID: UUID?
    var toAccountID: UUID?
    var categoryID: UUID?
    var payee: String
    var note: String
    var createdAt: Date
    var updatedAt: Date
    var givePercent: Double? = nil
    var isChecked: Bool? = nil
    var isCheckedOnToAccount: Bool? = nil
    /// Only for a transaction divided across categories (then `categoryID` is nil).
    var splits: [SplitDTO]? = nil
    /// The recurring bill this transaction paid, and for which due date.
    var billID: UUID? = nil
    var billDueDate: Date? = nil
    var receipt: ReceiptDTO? = nil
    /// Expenses: the part you get back, which is in `toAccountID`.
    var owedMinor: Int? = nil
    /// Repayments: what the money was for, "<id>=<amount>;…".
    var repays: String? = nil
}

/// The receipt of a transaction. The picture or PDF is stored as base64 text.
struct ReceiptDTO: Codable {
    var id: UUID
    /// "jpeg" or "pdf".
    var kind: String
    var data: Data
    var createdAt: Date
}

/// A recurring bill. `categoryParts` is in the same text form as the database ("<id>=<amount>;…").
struct BillDTO: Codable {
    var id: UUID
    var name: String
    var kind: String
    var amountMinor: Int?
    var startDate: Date
    var accountID: UUID?
    var categoryParts: String
    var givePercent: Double
    var note: String
    var createdAt: Date
    var markedPaid: String
    /// Planned prices for single months, "2026-12=85000;…" (or due dates, see `RecurringBill.monthPricesRaw`).
    var monthPrices: String? = nil
    /// How often it comes, e.g. 3 and "month". Without them (older files): every month.
    var everyCount: Int? = nil
    var everyUnit: String? = nil
    var scheduleSetAt: Date? = nil
    /// Transfers only: the receiving account.
    var toAccountID: UUID? = nil
}

/// A mortgage group: a loan account and its interest category, by id.
struct MortgageDTO: Codable {
    var id: UUID
    var name: String
    var accountID: UUID?
    var categoryID: UUID?
    var createdAt: Date
    /// Income categories counted against the mortgage, "uuid,uuid".
    var incomeCategoryIDs: String? = nil
}

/// One category's share of a split transaction.
struct SplitDTO: Codable {
    var categoryID: UUID?
    var amountMinor: Int
}

struct BudgetDTO: Codable {
    var id: UUID
    var name: String
    var amountMinor: Int
    var period: String
    var categoryID: UUID?
    var showOnHome: Bool
    var startDate: Date
    var createdAt: Date
    var isArchived: Bool? = nil
}

struct ImportSummary {
    var accounts = 0
    var categories = 0
    var transactions = 0
    var budgets = 0
    var bills = 0
    var mortgages = 0
    var shifts = 0

    var description: String {
        let money = L("\(transactions) transactions, \(accounts) accounts, \(categories) categories, \(budgets) budgets, \(bills) recurring bills and \(mortgages) loans imported.")
        return shifts == 0 ? money : money + " " + L("Work shifts imported: \(shifts).")
    }
}

enum BackupError: LocalizedError {
    case notABackup
    case newerVersion(Int)

    var errorDescription: String? {
        switch self {
        case .notABackup: return L("This file is not a FourFold backup.")
        case .newerVersion(let v): return L("This backup was made by a newer version of the app (format \(v)). Update the app first.")
        }
    }
}

@MainActor
enum BackupService {

    // MARK: Export

    static func makeBackup(from context: ModelContext) throws -> BackupFile {
        let accounts = try context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))
        let categories = try context.fetch(FetchDescriptor<MoneyCategory>(sortBy: [SortDescriptor(\.sortOrder)]))
        let transactions = try context.fetch(FetchDescriptor<MoneyTransaction>(sortBy: [SortDescriptor(\.date)]))
        let budgets = try context.fetch(FetchDescriptor<Budget>())
        let bills = try context.fetch(FetchDescriptor<RecurringBill>())
        let mortgages = try context.fetch(FetchDescriptor<MortgageGroup>())

        var file = BackupFile()
        file.exportedAt = .now
        file.accounts = accounts.map {
            AccountDTO(id: $0.id, name: $0.name, type: $0.typeRaw, currencyCode: $0.currencyCode,
                       openingBalanceMinor: $0.openingBalanceMinor, openingDate: $0.openingDate,
                       institution: $0.institution, creditLimitMinor: $0.creditLimitMinor,
                       interestRate: $0.interestRate, colorHex: $0.colorHex,
                       includeInTotals: $0.includeInTotals, isArchived: $0.isArchived,
                       sortOrder: $0.sortOrder, notes: $0.notes, createdAt: $0.createdAt,
                       isOwedToMe: $0.isOwedToMe ? true : nil)
        }
        file.categories = categories.map {
            CategoryDTO(id: $0.id, name: $0.name, kind: $0.kindRaw, symbol: $0.symbol, colorHex: $0.colorHex,
                        parentID: $0.parent?.id, isArchived: $0.isArchived, sortOrder: $0.sortOrder,
                        createdAt: $0.createdAt, isGiving: $0.isGiving,
                        isGift: Preferences.isMarkedAsGift($0),
                        isTravel: Preferences.isMarkedAsTravel($0),
                        isNonGiving: Preferences.isMarkedAsNonGiving($0))
        }
        file.transactions = transactions.map {
            TransactionDTO(id: $0.id, date: $0.date, amountMinor: $0.amountMinor, kind: $0.kindRaw,
                           accountID: $0.account?.id, toAccountID: $0.toAccount?.id,
                           categoryID: $0.category?.id, payee: $0.payee, note: $0.note,
                           createdAt: $0.createdAt, updatedAt: $0.updatedAt, givePercent: $0.givePercent,
                           isChecked: $0.isChecked, isCheckedOnToAccount: $0.isCheckedOnToAccount,
                           splits: $0.isSplit
                               ? $0.sortedSplits.map { SplitDTO(categoryID: $0.category?.id, amountMinor: $0.amountMinor) }
                               : nil,
                           billID: $0.billID, billDueDate: $0.billDueDate,
                           receipt: $0.receipt.map {
                               ReceiptDTO(id: $0.id, kind: $0.kindRaw, data: $0.data, createdAt: $0.createdAt)
                           },
                           owedMinor: $0.owedMinor == 0 ? nil : $0.owedMinor,
                           repays: $0.repaysRaw.isEmpty ? nil : $0.repaysRaw)
        }
        file.budgets = budgets.map {
            BudgetDTO(id: $0.id, name: $0.name, amountMinor: $0.amountMinor, period: $0.periodRaw,
                      categoryID: $0.category?.id, showOnHome: $0.showOnHome, startDate: $0.startDate,
                      createdAt: $0.createdAt, isArchived: $0.isArchived)
        }
        file.bills = bills.map {
            BillDTO(id: $0.id, name: $0.name, kind: $0.kindRaw, amountMinor: $0.amountMinor,
                    startDate: $0.startDate, accountID: $0.accountID, categoryParts: $0.categoryPartsRaw,
                    givePercent: $0.givePercent, note: $0.note, createdAt: $0.createdAt,
                    markedPaid: $0.markedPaidRaw, monthPrices: $0.monthPricesRaw,
                    everyCount: $0.everyCount, everyUnit: $0.everyUnitRaw, scheduleSetAt: $0.scheduleSetAt,
                    toAccountID: $0.toAccountID)
        }
        file.mortgages = mortgages.map {
            MortgageDTO(id: $0.id, name: $0.name, accountID: $0.accountID, categoryID: $0.categoryID,
                        createdAt: $0.createdAt, incomeCategoryIDs: $0.incomeCategoryIDsRaw)
        }
        file.givePercent = Preferences.givePercent
        file.workTime = try WorkTimeBackup.make(from: context)
        return file
    }

    static func encode(_ backup: BackupFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(backup)
    }

    /// Reads a file picked by the user.
    static func read(_ url: URL) throws -> BackupFile {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> BackupFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(BackupFile.self, from: data),
              ["fourfold-backup", "spendly-backup"].contains(backup.format) else {
            throw BackupError.notABackup
        }
        if backup.schemaVersion > BackupFile.currentVersion { throw BackupError.newerVersion(backup.schemaVersion) }
        return backup
    }

    /// All transactions as CSV, for opening in Numbers / Excel / Google Sheets.
    static func transactionsCSV(from context: ModelContext) throws -> Data {
        let transactions = try context.fetch(FetchDescriptor<MoneyTransaction>(sortBy: [SortDescriptor(\.date)]))
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"

        func field(_ s: String) -> String {
            if s.contains(",") || s.contains("\"") || s.contains("\n") {
                return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return s
        }

        var lines = ["date,kind,amount,currency,account,to_account,category,parent_category,payee,note,id,to_account_amount"]
        for t in transactions {
            let row = [
                dateFormatter.string(from: t.date),
                t.kindRaw,
                Money.csvString(t.kind == .expense ? -t.amountMinor : t.amountMinor),
                t.account?.currencyCode ?? "",
                t.account?.name ?? "",
                t.toAccount?.name ?? "",
                // A split transaction lists every part: "Groceries (412.50); Household (89.90)".
                t.isSplit
                    ? t.sortedSplits.map { "\($0.category?.name ?? "Uncategorized") (\(Money.csvString($0.amountMinor)))" }
                        .joined(separator: "; ")
                    : (t.category?.name ?? ""),
                t.isSplit ? "" : (t.category?.parent?.name ?? ""),
                t.payee,
                t.note,
                t.id.uuidString,
                // All of a transfer, or the part of an expense you get back.
                t.movedMinor == 0 ? "" : Money.csvString(t.movedMinor)
            ].map(field)
            lines.append(row.joined(separator: ","))
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    // MARK: Import

    enum ImportMode {
        /// Keep existing data; records with the same id are updated, new ones are added.
        case merge
        /// Delete everything first, then import. Best when moving to a new phone.
        case replace
    }

    /// The caller saves, once: then the old data is only gone when the new data is in place.
    @discardableResult
    static func restore(_ backup: BackupFile, into context: ModelContext, mode: ImportMode) throws -> ImportSummary {
        if mode == .replace {
            try SeedData.deleteEverything(in: context)
        }

        var accounts: [UUID: Account] = [:]
        for a in try context.fetch(FetchDescriptor<Account>()) { accounts[a.id] = a }
        var categories: [UUID: MoneyCategory] = [:]
        for c in try context.fetch(FetchDescriptor<MoneyCategory>()) { categories[c.id] = c }
        var transactions: [UUID: MoneyTransaction] = [:]
        for t in try context.fetch(FetchDescriptor<MoneyTransaction>()) { transactions[t.id] = t }
        var budgets: [UUID: Budget] = [:]
        for b in try context.fetch(FetchDescriptor<Budget>()) { budgets[b.id] = b }
        var bills: [UUID: RecurringBill] = [:]
        for b in try context.fetch(FetchDescriptor<RecurringBill>()) { bills[b.id] = b }

        var summary = ImportSummary()

        for dto in backup.accounts {
            let a: Account
            if let existing = accounts[dto.id] {
                a = existing
            } else {
                a = Account(name: dto.name, type: .other)
                a.id = dto.id
                context.insert(a)
                accounts[dto.id] = a
            }
            a.name = dto.name
            a.typeRaw = dto.type
            a.currencyCode = dto.currencyCode
            a.openingBalanceMinor = dto.openingBalanceMinor
            a.openingDate = dto.openingDate
            a.institution = dto.institution
            a.creditLimitMinor = dto.creditLimitMinor
            a.interestRate = dto.interestRate
            a.colorHex = dto.colorHex
            a.includeInTotals = dto.includeInTotals
            a.isArchived = dto.isArchived
            a.sortOrder = dto.sortOrder
            a.notes = dto.notes
            a.createdAt = dto.createdAt
            a.isOwedToMe = dto.isOwedToMe ?? false
            summary.accounts += 1
        }

        // Categories in two passes: create all, then link parents.
        for dto in backup.categories {
            let c: MoneyCategory
            if let existing = categories[dto.id] {
                c = existing
            } else {
                c = MoneyCategory(name: dto.name, kind: .expense)
                c.id = dto.id
                context.insert(c)
                categories[dto.id] = c
            }
            c.name = dto.name
            c.kindRaw = dto.kind
            c.symbol = dto.symbol
            c.colorHex = dto.colorHex
            c.isArchived = dto.isArchived
            c.sortOrder = dto.sortOrder
            c.createdAt = dto.createdAt
            c.isGiving = dto.isGiving ?? false
            if let isGift = dto.isGift { Preferences.markAsGift(c, isGift) }
            if dto.isTravel == true { Preferences.markAsTravel(c) }
            if let isNonGiving = dto.isNonGiving { Preferences.markAsNonGiving(c, isNonGiving) }
            summary.categories += 1
        }
        for dto in backup.categories {
            categories[dto.id]?.parent = dto.parentID.flatMap { categories[$0] }
        }

        for dto in backup.transactions {
            let t: MoneyTransaction
            if let existing = transactions[dto.id] {
                t = existing
            } else {
                t = MoneyTransaction()
                t.id = dto.id
                context.insert(t)
                transactions[dto.id] = t
            }
            t.date = dto.date
            t.amountMinor = dto.amountMinor
            t.kindRaw = dto.kind
            t.payee = dto.payee
            t.note = dto.note
            t.createdAt = dto.createdAt
            t.updatedAt = dto.updatedAt
            t.givePercent = dto.givePercent ?? 0
            t.isChecked = dto.isChecked ?? false
            t.isCheckedOnToAccount = dto.isCheckedOnToAccount ?? false
            t.billID = dto.billID
            t.billDueDate = dto.billDueDate
            t.owedMinor = dto.owedMinor ?? 0
            t.repaysRaw = dto.repays ?? ""
            t.account = dto.accountID.flatMap { accounts[$0] }
            t.toAccount = dto.toAccountID.flatMap { accounts[$0] }
            t.category = dto.categoryID.flatMap { categories[$0] }
            let parts = (dto.splits ?? []).map {
                (category: $0.categoryID.flatMap { categories[$0] }, amountMinor: $0.amountMinor)
            }
            if parts.count > 1 {
                t.setCategoryParts(parts, in: context)
            } else if t.isSplit {
                for old in t.splits ?? [] { context.delete(old) }
                t.splits = []
            }
            // A backup without this receipt (e.g. made before it was added) leaves it in place.
            if let receipt = dto.receipt, receipt.id != t.receipt?.id {
                t.setReceipt(ReceiptFile(id: receipt.id, data: receipt.data,
                                         kind: ReceiptFile.Kind(rawValue: receipt.kind) ?? .jpeg),
                             in: context)
                t.receipt?.createdAt = receipt.createdAt
            }
            summary.transactions += 1
        }

        for dto in backup.budgets {
            let b: Budget
            if let existing = budgets[dto.id] {
                b = existing
            } else {
                b = Budget(name: dto.name, amountMinor: dto.amountMinor)
                b.id = dto.id
                context.insert(b)
                budgets[dto.id] = b
            }
            b.name = dto.name
            b.amountMinor = dto.amountMinor
            b.periodRaw = dto.period
            b.showOnHome = dto.showOnHome
            b.isArchived = dto.isArchived ?? false
            b.startDate = dto.startDate
            b.createdAt = dto.createdAt
            b.category = dto.categoryID.flatMap { categories[$0] }
            summary.budgets += 1
        }

        for dto in backup.bills ?? [] {
            let b: RecurringBill
            if let existing = bills[dto.id] {
                b = existing
            } else {
                b = RecurringBill(name: dto.name, kind: .expense, amountMinor: nil, startDate: dto.startDate)
                b.id = dto.id
                context.insert(b)
                bills[dto.id] = b
            }
            b.name = dto.name
            b.kindRaw = dto.kind
            b.amountMinor = dto.amountMinor
            b.startDate = dto.startDate
            b.accountID = dto.accountID
            b.categoryPartsRaw = dto.categoryParts
            b.givePercent = dto.givePercent
            b.note = dto.note
            b.createdAt = dto.createdAt
            b.markedPaidRaw = dto.markedPaid
            b.monthPricesRaw = dto.monthPrices ?? ""
            b.everyCount = dto.everyCount ?? BillFrequency.monthly.count
            b.everyUnitRaw = dto.everyUnit ?? BillFrequency.monthly.unit.rawValue
            b.scheduleSetAt = dto.scheduleSetAt
            b.toAccountID = dto.toAccountID
            summary.bills += 1
        }

        var mortgages: [UUID: MortgageGroup] = [:]
        for m in try context.fetch(FetchDescriptor<MortgageGroup>()) { mortgages[m.id] = m }
        for dto in backup.mortgages ?? [] {
            let m: MortgageGroup
            if let existing = mortgages[dto.id] {
                m = existing
            } else {
                m = MortgageGroup(name: dto.name, accountID: dto.accountID, categoryID: dto.categoryID)
                m.id = dto.id
                context.insert(m)
                mortgages[dto.id] = m
            }
            m.name = dto.name
            m.accountID = dto.accountID
            m.categoryID = dto.categoryID
            m.createdAt = dto.createdAt
            m.incomeCategoryIDsRaw = dto.incomeCategoryIDs ?? ""
            summary.mortgages += 1
        }

        if let workTime = backup.workTime {
            try workTime.restore(into: context)
            summary.shifts = workTime.shifts.count
        }

        if mode == .replace, let percent = backup.givePercent { Preferences.setGivePercent(percent) }
        return summary
    }
}

// MARK: - File wrapper used by the system "Save to Files" dialog

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
