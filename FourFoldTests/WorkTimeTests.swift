import Foundation
import SwiftData
import Testing

@MainActor
@Suite("Work time tracking")
struct WorkTimeTests {
    let book = TestBook()
    /// kr 200 an hour, kr 300 more for each hour after 10 hours, and kr 150 for closing.
    let rates = PayRates(hourlyMinor: 20_000, closingMinor: 15_000, overtimeMinor: 30_000, overtimeAfterMinutes: 600)

    private func time(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day(2026, 1, 1))!
    }

    private func pay(_ hours: Double, closing: Bool = false) -> ShiftPay {
        ShiftPay(minutes: Int(hours * 60), hasClosing: closing, rates: rates)
    }

    @discardableResult
    private func shift(_ date: Date, _ from: Date, _ to: Date, type: ShiftType? = nil, closing: Bool = false) -> WorkShift {
        let times = WorkTime.times(on: date, from: from, to: to)
        let shift = WorkShift(start: times.start, end: times.end, typeID: type?.id, hasClosing: closing, rates: rates)
        book.context.insert(shift)
        return shift
    }

    // MARK: Pay

    @Test("Hours times the hourly pay, with the closing addition when you close")
    func ordinary() {
        #expect(pay(8).totalMinor == 160_000)
        #expect(pay(7.25).totalMinor == 145_000)
        #expect(pay(8, closing: true).totalMinor == 175_000)
        #expect(pay(0).totalMinor == 0)
    }

    @Test("Overtime is added on top of the hourly pay, only for the hours past the limit")
    func overtime() {
        #expect(pay(10).overtimeMinutes == 0)
        #expect(pay(10).totalMinor == 200_000)
        #expect(pay(10.25).overtimeMinutes == 15)
        #expect(pay(10.25).totalMinor == 205_000 + 7_500)
        let long = pay(12, closing: true)
        #expect(long.hourlyMinor == 240_000)
        #expect(long.overtimeMinor == 60_000)
        #expect(long.closingMinor == 15_000)
        #expect(long.totalMinor == 315_000)
    }

    @Test("Without overtime, a long shift is paid the same all the way")
    func noOvertime() {
        let pay = ShiftPay(minutes: 720, hasClosing: false, rates: PayRates(hourlyMinor: 20_000))
        #expect(pay.overtimeMinutes == 0)
        #expect(pay.totalMinor == 240_000)
    }

    @Test("Odd amounts are rounded to a whole øre")
    func rounding() {
        let rates = PayRates(hourlyMinor: 21_345)
        #expect(ShiftPay(minutes: 1, hasClosing: false, rates: rates).totalMinor == 356)      // 355,75
        #expect(ShiftPay(minutes: 465, hasClosing: false, rates: rates).totalMinor == 165_424) // 165 423,75
    }

    // MARK: Times

    @Test("A shift past midnight ends the next day, and belongs to the day it started")
    func midnight() {
        let night = shift(day(2026, 12, 31), time(16), time(1, 30))
        #expect(night.pay.minutes == 570)
        #expect(Bills.key(night.start) == "2026-12-31")
        #expect(Bills.key(night.end) == "2027-01-01")
        #expect(WorkTime.shifts([night], inMonthOf: day(2026, 12, 1)).count == 1)
        #expect(WorkTime.shifts([night], inMonthOf: day(2027, 1, 1)).isEmpty)
        #expect(WorkTime.shifts([night], on: day(2027, 1, 1)).isEmpty)
    }

    @Test("The same start and end is no time at all, not a whole day")
    func empty() {
        #expect(shift(day(2026, 5, 4), time(9), time(9)).pay.minutes == 0)
    }

    @Test("Times go to the nearest quarter, on the same day")
    func quarters() {
        func rounded(_ hour: Int, _ minute: Int) -> Date { WorkTime.roundedToQuarter(time(hour, minute)) }
        #expect(rounded(8, 7) == time(8))
        #expect(rounded(8, 8) == time(8, 15))
        #expect(rounded(8, 45) == time(8, 45))
        #expect(rounded(8, 53) == time(9))
        #expect(rounded(23, 58) == time(23, 45))
        #expect(WorkTime.isOnQuarter(time(8, 30)))
        #expect(!WorkTime.isOnQuarter(time(8, 31)))
    }

    @Test("A new shift starts with the hours of the last one of its type")
    func suggested() {
        let evening = ShiftType(name: "Evening", colorHex: "9BAA92")
        let early = ShiftType(name: "Early", colorHex: "9BAA92")
        book.context.insert(evening)
        book.context.insert(early)
        let shifts = [shift(day(2026, 3, 2), time(15, 7), time(0, 20), type: evening),
                      shift(day(2026, 3, 1), time(12), time(20), type: evening),
                      shift(day(2026, 3, 3), time(7), time(14), type: early),
                      shift(day(2026, 3, 4), time(1), time(2))]
        func hours(_ type: ShiftType, rounded: Bool) -> String {
            let times = WorkTime.suggestedTimes(for: type, on: day(2026, 4, 9), shifts: shifts, rounded: rounded)
            return [times.start, times.end].map {
                let clock = Calendar.current.dateComponents([.hour, .minute], from: $0)
                return "\(Bills.key($0)) " + String(format: "%02d:%02d", clock.hour!, clock.minute!)
            }.joined(separator: " ")
        }
        #expect(hours(evening, rounded: false) == "2026-04-09 15:07 2026-04-10 00:20")
        #expect(hours(evening, rounded: true) == "2026-04-09 15:00 2026-04-10 00:15")
        #expect(hours(early, rounded: true) == "2026-04-09 07:00 2026-04-09 14:00")
        let first = WorkTime.suggestedTimes(for: early, on: day(2026, 4, 9), shifts: [], rounded: true)
        #expect(ShiftPay(from: first.start, to: first.end, hasClosing: false, rates: rates).minutes == 480)
    }

    // MARK: Types and rates

    @Test("A type has its own hourly pay, or follows the usual one")
    func types() {
        let usual = WorkPay(rates: rates)
        let saturday = ShiftType(name: "Saturday", colorHex: "9BAA92", hourlyMinor: 25_000)
        let evening = ShiftType(name: "Evening", colorHex: "9BAA92")
        usual.hourlyMinor = 21_000
        #expect(usual.rates(for: evening).hourlyMinor == 21_000)
        #expect(usual.rates(for: saturday).hourlyMinor == 25_000)
        #expect(usual.rates(for: saturday).overtimeMinor == 30_000)
    }

    @Test("A raise, or deleting the type, doesn't change shifts that are already saved")
    func keepsPay() throws {
        let usual = WorkPay(rates: rates), evening = ShiftType(name: "Evening", colorHex: "9BAA92")
        book.context.insert(usual)
        book.context.insert(evening)
        let worked = shift(day(2026, 3, 2), time(15), time(23), type: evening)
        #expect(WorkTime.name(of: worked, types: [evening]) == "Evening")
        usual.hourlyMinor = 50_000
        book.context.delete(evening)
        try book.context.save()
        #expect(worked.pay.totalMinor == 160_000)
        #expect(WorkTime.name(of: worked, types: []) == "Shift")
    }

    @Test("A shift without a type keeps its hours and pay")
    func noType() {
        let worked = shift(day(2026, 3, 2), time(9), time(17))
        #expect(WorkTime.name(of: worked, types: [ShiftType(name: "Evening", colorHex: "9BAA92")]) == "Shift")
        #expect(worked.pay.totalMinor == 160_000)
    }

    @Test("A month is paid on the 12th of the next one")
    func payday() {
        func start(_ date: Date) -> Date { Calendar.current.startOfDay(for: date) }
        #expect(WorkTime.payday(forMonthOf: day(2026, 12, 27)) == start(day(2027, 1, 12)))
        #expect(WorkTime.payday(forMonthOf: day(2026, 1, 31)) == start(day(2026, 2, 12)))
        #expect(WorkTime.payday(forMonthOf: day(2026, 3, 1)) == start(day(2026, 4, 12)))
    }

    @Test("The month's pay goes in the salary category, in either language, when there is one in use")
    func salaryCategory() {
        func salary(_ categories: [MoneyCategory]) -> MoneyCategory? { SeedData.category("Salary", .income, in: categories) }
        let expense = book.category("Salary"), old = book.category("Salary", kind: .income, isArchived: true)
        let refunds = book.category("Refunds", kind: .income)
        #expect(salary([expense, old, refunds]) == nil)
        let norwegian = book.category("lønn", kind: .income)
        #expect(salary([expense, old, refunds, norwegian]) === norwegian)
        let english = book.category("Salary", kind: .income)
        #expect(salary([refunds, english]) === english)
    }

    @Test("A type has the icon you chose, or one that follows the closing addition")
    func icons() {
        let frog = ShiftType(name: "Frog", colorHex: "9BAA92", symbol: "frog.fill")
        let plain = ShiftType(name: "Plain", colorHex: "9BAA92")
        #expect(WorkTime.symbol(for: frog, hasClosing: true) == "frog.fill")
        #expect(WorkTime.symbol(for: plain, hasClosing: true) == "moon.fill")
        #expect(WorkTime.symbol(for: plain, hasClosing: false) == "clock.fill")
        #expect(WorkTime.symbol(for: nil, hasClosing: false) == "clock.fill")
    }

    // MARK: Text

    @Test("Hours as text, and typed hours as minutes")
    func text() {
        #expect([480, 450, 45, 0].map(WorkTime.text(minutes:)) == ["8 h", "7 h 30 min", "45 min", "0 h"])
        #expect(["10", "7,5", "7.25", "", "x"].map(WorkTime.minutes(fromHours:)) == [600, 450, 435, nil, nil])
        #expect(WorkTime.hoursText(450) == "7,5")
        #expect(WorkTime.money(21_345) == "kr\u{00A0}213,45")
        #expect(WorkTime.money(20_000) == "kr\u{00A0}200")
    }

    @Test("Shift types are in the order they were made, until you move one")
    func moveTypes() throws {
        for (index, name) in ["A", "B", "C"].enumerated() {
            let type = ShiftType(name: name, colorHex: "9BAA92")
            type.createdAt = day(2026, 1, 1 + index)
            book.context.insert(type)
        }
        func types() throws -> [ShiftType] { try book.context.fetch(FetchDescriptor(sortBy: ShiftType.inOrder)) }
        var all = try types()
        #expect(all.map(\.name) == ["A", "B", "C"])
        book.context.move(all[2], to: all[0], in: all)
        all = try types()
        #expect(all.map(\.name) == ["C", "A", "B"])
        book.context.move(all[0], to: all[1], in: all)
        #expect(try types().map(\.name) == ["A", "C", "B"])
    }

    // MARK: Backup

    @Test("The backup has the shifts, and deleting everything takes them away")
    func backup() throws {
        let usual = WorkPay(rates: rates)
        let evening = ShiftType(name: "Evening", colorHex: "9BAA92", symbol: "frog.fill", hourlyMinor: 22_000, hasClosing: true, sortOrder: 3)
        book.context.insert(usual)
        book.context.insert(evening)
        shift(day(2026, 3, 2), time(15), time(1), type: evening, closing: true)
        shift(day(2026, 3, 3), time(9), time(21))
        try book.context.save()

        func contents(_ context: ModelContext) throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(WorkTimeBackup.make(from: context))
        }
        let before = try contents(book.context)
        let file = try BackupService.decode(BackupService.encode(BackupService.makeBackup(from: book.context)))

        // Merging twice doesn't double anything, and Replace puts back what was there.
        for mode in [BackupService.ImportMode.merge, .merge, .replace] {
            #expect(try BackupService.restore(file, into: book.context, mode: mode).shifts == 2)
            try book.context.save()
            #expect(try contents(book.context) == before)
        }

        try SeedData.deleteEverything(in: book.context)
        try book.context.save()
        #expect(try WorkTimeBackup.make(from: book.context) == nil)
        #expect(try BackupService.makeBackup(from: book.context).workTime == nil)
    }

    @Test("Merging keeps the pay you have set up on this phone")
    func mergeKeepsPay() throws {
        book.context.insert(WorkPay(rates: rates))
        let other = WorkTimeBackup(pay: .init(id: UUID(), hourlyMinor: 1, closingMinor: 1, overtimeMinor: nil,
                                              overtimeAfterMinutes: 0, createdAt: day(2026, 1, 1)))
        try other.restore(into: book.context)
        try book.context.save()
        #expect(try book.context.fetch(FetchDescriptor<WorkPay>()).map(\.rates) == [rates])
    }
}

@MainActor
@Suite("Upgrading the database")
struct UpgradeTests {
    /// Fills a database on disk of an old version, then opens it the way the app does.
    private func upgrade(from old: any VersionedSchema.Type, fill: (ModelContext) -> Void, check: (ModelContext) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.store")

        func open(_ version: any VersionedSchema.Type, plan: (any SchemaMigrationPlan.Type)?) throws -> ModelContainer {
            let schema = Schema(versionedSchema: version)
            return try ModelContainer(for: schema, migrationPlan: plan, configurations: [ModelConfiguration(schema: schema, url: url)])
        }
        do {
            let container = try open(old, plan: nil)
            fill(container.mainContext)
            try container.mainContext.save()
        }
        // The container has to stay alive while its context is used.
        let new = try open(SchemaV15.self, plan: FourFoldMigrationPlan.self)
        try withExtendedLifetime(new) { try check(new.mainContext) }
    }

    @Test("A version 11 database keeps everything, and can hold shifts")
    func fromVersion11() throws {
        try upgrade(from: SchemaV11.self) { context in
            let account = SchemaV11.Account(), t = SchemaV11.MoneyTransaction(), bill = SchemaV11.RecurringBill()
            account.name = "Main"
            t.amountMinor = 12_300
            bill.note = "Netflix"
            bill.everyCount = 2
            context.insert(account)
            context.insert(t)
            context.insert(bill)
            t.account = account
        } check: { context in
            #expect(try context.fetch(FetchDescriptor<Account>()).map(\.balanceMinor) == [-12_300])
            #expect(try context.fetch(FetchDescriptor<RecurringBill>()).map(\.everyCount) == [2])
            context.insert(WorkShift(start: .now, end: .now, rates: PayRates(hourlyMinor: 20_000)))
            try context.save()
            #expect(try context.fetch(FetchDescriptor<WorkShift>()).count == 1)
        }
    }

    @Test("A version 12 database keeps its shifts, and its shift types can get an icon")
    func fromVersion12() throws {
        let id = UUID()
        try upgrade(from: SchemaV12.self) { context in
            let account = SchemaV11.Account(), t = SchemaV11.MoneyTransaction()
            t.amountMinor = 12_300
            context.insert(account)
            context.insert(t)
            t.account = account
            let pay = SchemaV12.WorkPay(), type = SchemaV12.ShiftType(), shift = SchemaV12.WorkShift()
            pay.hourlyMinor = 20_000
            type.id = id
            type.name = "Evening"
            type.hasClosing = true
            shift.typeID = id
            shift.start = day(2026, 3, 2)
            shift.end = shift.start.addingTimeInterval(8 * 3600)
            shift.hourlyMinor = 20_000
            context.insert(pay)
            context.insert(type)
            context.insert(shift)
        } check: { context in
            #expect(try context.fetch(FetchDescriptor<Account>()).map(\.balanceMinor) == [-12_300])
            #expect(try context.fetch(FetchDescriptor<WorkPay>()).map(\.hourlyMinor) == [20_000])
            let types = try context.fetch(FetchDescriptor<ShiftType>())
            let shift = try #require(try context.fetch(FetchDescriptor<WorkShift>()).first)
            #expect(shift.pay.totalMinor == 160_000)
            #expect(WorkTime.name(of: shift, types: types) == "Evening")
            #expect(types.map(\.symbol) == [nil])
            types.first?.symbol = "frog.fill"
            try context.save()
        }
    }

    @Test("A version 13 database keeps its shift types, in the order they were made")
    func fromVersion13() throws {
        try upgrade(from: SchemaV13.self) { context in
            for (index, name) in ["Second", "First"].enumerated() {
                let type = SchemaV13.ShiftType()
                type.name = name
                type.symbol = "frog.fill"
                type.hourlyMinor = 25_000
                type.createdAt = day(2026, 1, 2 - index)
                context.insert(type)
            }
            let shift = SchemaV12.WorkShift()
            shift.hourlyMinor = 20_000
            context.insert(shift)
        } check: { context in
            let types = try context.fetch(FetchDescriptor<ShiftType>(sortBy: ShiftType.inOrder))
            #expect(types.map(\.name) == ["First", "Second"])
            #expect(types.map(\.symbol) == ["frog.fill", "frog.fill"])
            #expect(types.map(\.hourlyMinor) == [25_000, 25_000])
            #expect(try context.fetch(FetchDescriptor<WorkShift>()).map(\.hourlyMinor) == [20_000])
            context.move(types[1], to: types[0], in: types)
            #expect(try context.fetch(FetchDescriptor<ShiftType>(sortBy: ShiftType.inOrder)).map(\.name) == ["Second", "First"])
        }
    }
}
