import Foundation
import SwiftData
import Testing

@MainActor
@Suite("Backup")
struct BackupTests {
    /// Everything there can be in a backup.
    private func fullBook() throws -> TestBook {
        let book = TestBook()
        let main = book.account("Main", 1_000), loan = book.account("Loan", -5_000, type: .loan)
        let food = book.category("Food"), snacks = book.category("Snacks", in: food, order: 1)
        book.income(500, day(2026, 1, 2), to: main, give: 10)
        book.transfer(100, day(2026, 1, 3), from: main, to: loan).setChecked(true, in: loan)
        let divided = book.expense(90, day(2026, 1, 4), from: main, payee: "Rema 1000")
        divided.setCategoryParts([(food, 3_000), (snacks, 6_000)], in: book.context)
        divided.setReceipt(ReceiptFile(data: Data([1, 2, 3]), kind: .jpeg), in: book.context)
        let bill = book.bill(90, from: day(2026, 1, 4), every: BillFrequency(count: 2, unit: .week))
        bill.accountID = main.id
        bill.parts = [RecurringBill.Part(categoryID: food.id, amountMinor: 9_000)]
        bill.setPlannedPrice(9_500, for: day(2026, 1, 18))
        bill.setMarkedPaid(true, day(2026, 1, 18))
        book.pay(bill, due: day(2026, 1, 4), 90)
        let budget = Budget(name: "Food", amountMinor: 50_000)
        book.context.insert(budget)
        budget.category = food
        book.context.insert(MortgageGroup(name: "Loan", accountID: loan.id, categoryID: food.id))
        try book.context.save()
        return book
    }

    /// The backup as text, without the time it was made, to compare two of them.
    private func contents(_ book: TestBook) throws -> String {
        var backup = try BackupService.makeBackup(from: book.context)
        backup.exportedAt = .distantPast
        backup.accounts.sort { $0.id.uuidString < $1.id.uuidString }
        backup.categories.sort { $0.id.uuidString < $1.id.uuidString }
        backup.transactions.sort { $0.id.uuidString < $1.id.uuidString }
        return String(decoding: try BackupService.encode(backup), as: UTF8.self)
    }

    @Test("Everything comes back on a new phone")
    func newPhone() throws {
        let old = try fullBook(), new = TestBook()
        let file = try BackupService.decode(BackupService.encode(BackupService.makeBackup(from: old.context)))
        let summary = try BackupService.restore(file, into: new.context, mode: .replace)
        try new.context.save()
        #expect(try contents(new) == contents(old))
        #expect(summary.transactions == 4)
        #expect(try new.accounts().map(\.balanceMinor) == old.accounts().map(\.balanceMinor))
        #expect(try new.context.fetch(FetchDescriptor<Receipt>()).map(\.data) == [Data([1, 2, 3])])
    }

    @Test("Replace takes away what was there, and Merge keeps it without doubling anything")
    func replaceAndMerge() throws {
        let book = try fullBook()
        let before = try contents(book)
        let backup = try BackupService.makeBackup(from: book.context)

        try BackupService.restore(backup, into: book.context, mode: .merge)
        try book.context.save()
        #expect(try contents(book) == before)

        book.account("New since the backup")
        try BackupService.restore(backup, into: book.context, mode: .merge)
        #expect(try book.accounts().count == 3)
        try BackupService.restore(backup, into: book.context, mode: .replace)
        try book.context.save()
        #expect(try contents(book) == before)
    }

    @Test("Other files, and backups from a newer version, are refused")
    func refused() throws {
        #expect(throws: BackupError.self) { try BackupService.decode(Data("hello".utf8)) }
        #expect(throws: BackupError.self) { try BackupService.decode(Data(#"{"format":"something else"}"#.utf8)) }
        var newer = BackupFile()
        newer.schemaVersion = BackupFile.currentVersion + 1
        #expect(throws: BackupError.self) { try BackupService.decode(BackupService.encode(newer)) }
    }

    @Test("A backup from the first version still opens")
    func firstVersion() throws {
        let json = """
        {"format":"spendly-backup","schemaVersion":1,"exportedAt":"2025-01-01T00:00:00Z","budgets":[],
         "accounts":[{"id":"11111111-1111-1111-1111-111111111111","name":"Main","type":"checking","currencyCode":"NOK",
           "openingBalanceMinor":100,"openingDate":"2025-01-01T00:00:00Z","institution":"","colorHex":"56656F",
           "includeInTotals":true,"isArchived":false,"sortOrder":0,"notes":"","createdAt":"2025-01-01T00:00:00Z"}],
         "categories":[],
         "transactions":[{"id":"22222222-2222-2222-2222-222222222222","date":"2025-01-02T00:00:00Z","amountMinor":40,"kind":"expense",
           "accountID":"11111111-1111-1111-1111-111111111111","payee":"Kiwi","note":"",
           "createdAt":"2025-01-02T00:00:00Z","updatedAt":"2025-01-02T00:00:00Z"}]}
        """
        let book = TestBook()
        try BackupService.restore(BackupService.decode(Data(json.utf8)), into: book.context, mode: .replace)
        #expect(try book.accounts().map(\.balanceMinor) == [60])
    }

    @Test("The CSV has quotes around text with commas")
    func csv() throws {
        let book = TestBook()
        book.expense(10, day(2026, 1, 2), book.category("Food"), from: book.account("Main"), payee: "Kiwi, \"Oslo\"")
        try book.context.save()
        let lines = String(decoding: try BackupService.transactionsCSV(from: book.context), as: UTF8.self).split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[1].hasPrefix(#"2026-01-02,expense,-10.00,NOK,Main,,Food,,"Kiwi, ""Oslo""","#))
    }
}

@MainActor
@Suite("When saving fails")
struct SavingTests {
    @Test("A full phone is recognised, also when the reason is inside another error")
    func full() {
        LanguageSetting.shared.choose(.english)
        let full = NSError(domain: "NSSQLiteErrorDomain", code: 13)
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 134_030, userInfo: [NSUnderlyingErrorKey: full])
        #expect(UnsavedChanges.reason(full) == "Your iPhone is full. Free up some space and try again.")
        #expect(UnsavedChanges.reason(wrapped) == UnsavedChanges.reason(full))
        #expect(UnsavedChanges.reason(NSError(domain: "Other", code: 1)).hasPrefix("Could not save"))
    }
}
