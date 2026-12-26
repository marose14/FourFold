import Foundation
import Testing

@MainActor
@Suite("Recurring bills")
struct BillTests {
    let book = TestBook()
    let today = day(2026, 12, 26)

    private func overdue(_ bill: RecurringBill) throws -> [String] {
        Bills.overdue([bill], transactions: try book.transactions(), today: today).map { Bills.key($0.date) }
    }

    // MARK: Due dates

    @Test("The 31st is the last day of shorter months, and the 31st again after them")
    func endOfMonth() {
        let bill = book.bill(100, from: day(2026, 1, 31))
        #expect(Bills.dueDates(of: bill, from: day(2026, 1, 1), through: day(2026, 5, 31)).map(Bills.key)
                == ["2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31"])
    }

    @Test("Every second week, every third month and every year")
    func otherFrequencies() {
        func dates(_ count: Int, _ unit: BillFrequency.Unit, _ start: Date, to end: Date) -> [String] {
            Bills.dueDates(of: book.bill(100, from: start, every: BillFrequency(count: count, unit: unit)),
                           from: start, through: end).map(Bills.key)
        }
        #expect(dates(2, .week, day(2026, 12, 1), to: day(2026, 12, 31)) == ["2026-12-01", "2026-12-15", "2026-12-29"])
        #expect(dates(3, .month, day(2026, 1, 10), to: day(2026, 12, 31)) == ["2026-01-10", "2026-04-10", "2026-07-10", "2026-10-10"])
        // Counted from 29 February, so a leap year gets its own day back.
        #expect(dates(1, .year, day(2024, 2, 29), to: day(2028, 3, 1))
                == ["2024-02-29", "2025-02-28", "2026-02-28", "2027-02-28", "2028-02-29"])
    }

    @Test("Nothing is due before the bill starts, or in months it skips")
    func notDue() {
        let bill = book.bill(100, from: day(2026, 3, 5), every: BillFrequency(count: 2, unit: .month))
        #expect(Bills.dueDates(of: bill, inMonthOf: day(2026, 2, 1)).isEmpty)
        #expect(Bills.dueDates(of: bill, inMonthOf: day(2026, 4, 1)).isEmpty)
        #expect(Bills.nextDueDate(of: bill, from: day(2026, 3, 6)).map(Bills.key) == "2026-05-05")
    }

    // MARK: Paid or not

    @Test("Unpaid months are overdue, also today, and paid ones aren't")
    func overdueMonths() throws {
        let bill = book.bill(100, from: day(2026, 10, 26))
        book.pay(bill, due: day(2026, 11, 26), 100)
        #expect(try overdue(bill) == ["2026-10-26", "2026-12-26"])
    }

    @Test("Months from before the bill was added don't count")
    func addedLater() throws {
        let bill = book.bill(100, from: day(2025, 1, 5))
        bill.createdAt = day(2026, 11, 20)
        #expect(try overdue(bill) == ["2026-11-05", "2026-12-05"])
        #expect(Bills.status(of: bill, due: day(2026, 10, 5), transactions: [], today: today) == .untracked)
    }

    @Test("Moving a monthly bill to another day keeps paid months paid")
    func moveDay() throws {
        let bill = book.bill(10_000, from: day(2026, 10, 1))
        for month in 10...12 { book.pay(bill, due: day(2026, month, 1), 10_000) }
        bill.setSchedule(start: day(2026, 10, 15), frequency: .monthly)
        #expect(try overdue(bill) == [])
        #expect(Bills.total(of: [bill], inMonthOf: today, transactions: try book.transactions()).leftMinor == 0)
        #expect(!Bills.isPaid(bill, due: day(2027, 1, 15), in: try book.transactions()))
    }

    @Test("Moving a bill doesn't hide a month that really is unpaid")
    func moveUnpaid() throws {
        let bill = book.bill(10_000, from: day(2026, 10, 1))
        book.pay(bill, due: day(2026, 10, 1), 10_000)
        book.pay(bill, due: day(2026, 12, 1), 10_000)
        bill.setSchedule(start: day(2026, 10, 15), frequency: .monthly)
        #expect(try overdue(bill) == ["2026-11-15"])
    }

    @Test("Marking as paid works without a transaction, and follows when the bill is moved")
    func markedAsPaid() throws {
        let bill = book.bill(100, from: day(2026, 11, 1))
        bill.setMarkedPaid(true, day(2026, 11, 1))
        bill.setMarkedPaid(true, day(2026, 12, 1))
        bill.setSchedule(start: day(2026, 11, 15), frequency: .monthly)
        #expect(try overdue(bill) == [])
        bill.setMarkedPaid(false, day(2026, 12, 15))
        #expect(try overdue(bill) == ["2026-12-15"])
    }

    @Test("Each week of a weekly bill is paid on its own")
    func weekly() throws {
        let bill = book.bill(100, from: day(2026, 12, 7), every: BillFrequency(count: 1, unit: .week))
        book.pay(bill, due: day(2026, 12, 14), 100)
        #expect(try overdue(bill) == ["2026-12-07", "2026-12-21"])
    }

    // MARK: Prices

    @Test("A month's own price goes before the usual one, and stays when the day is moved")
    func plannedPrice() {
        let bill = book.bill(100, from: day(2026, 10, 1))
        bill.setPlannedPrice(15_000, for: day(2026, 12, 1))
        #expect(bill.price(for: day(2026, 11, 1)) == 10_000)
        bill.setSchedule(start: day(2026, 10, 20), frequency: .monthly)
        #expect(bill.price(for: day(2026, 12, 20)) == 15_000)
        bill.setPlannedPrice(nil, for: day(2026, 12, 20))
        #expect(bill.price(for: day(2026, 12, 20)) == 10_000)
    }

    @Test("A month's total uses what was really paid, and leaves income out")
    func monthTotal() throws {
        let rent = book.bill(10_000, from: day(2026, 12, 1))
        let power = book.bill(nil, from: day(2026, 12, 10))
        let saving = book.bill(500, from: day(2026, 12, 28), kind: .transfer)
        let salary = book.bill(40_000, from: day(2026, 12, 15), kind: .income)
        book.pay(rent, due: day(2026, 12, 1), 9_800)
        let total = Bills.total(of: [rent, power, saving, salary], inMonthOf: today, transactions: try book.transactions())
        #expect(total == Bills.MonthTotal(totalMinor: 1_030_000, leftMinor: 50_000, transfersMinor: 50_000, withoutPrice: 1))
    }
}
