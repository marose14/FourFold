import Foundation
import Testing

@MainActor
@Suite("Loans")
struct LoanTests {
    let book = TestBook()

    @Test("Month by month: what is owed, paid back and paid in interest")
    func history() throws {
        let main = book.account("Main", 10_000), loan = book.account("Loan", -5_000, type: .loan)
        let interest = book.category("Interest"), rent = book.category("Rent", kind: .income)
        book.transfer(1_000, day(2026, 1, 15), from: main, to: loan)
        book.transfer(500, day(2026, 3, 15), from: main, to: loan)
        book.expense(80, day(2026, 1, 15), interest, from: main)
        book.income(30, day(2026, 2, 1), to: main).category = rent
        let history = Mortgages.history(account: loan, category: interest, incomeCategoryIDs: [rent.id],
                                        transactions: try book.transactions(), now: day(2026, 3, 20))
        #expect(history.months.map(\.debt) == [400_000, 400_000, 350_000])
        #expect(history.debtAtStart == 500_000)
        #expect(history.paidBack == 150_000)
        #expect(history.interest == 8_000)
        #expect(history.months.last?.netCostSoFar == 5_000)
        #expect(history.paidOffShare == 0.3)
    }

    @Test("One big payment is extra, and a slightly bigger one isn't")
    func extraPayments() {
        let payments = Mortgages.split([1_000, 1_000, 1_200, 0, 9_000])
        #expect(payments.usual == 1_100)
        #expect(payments.regular == [1_000, 1_000, 1_200, 0, 1_100])
        #expect(payments.extra == 7_900)
        #expect(Mortgages.split([0, 0]).usual == 0)
    }

    @Test("Moving debt from one loan to another isn't paying it back")
    func betweenLoans() throws {
        let main = book.account("Main"), a = book.account("A", type: .loan), b = book.account("B", type: .loan)
        book.transfer(100, day(2026, 1, 5), from: main, to: a)
        book.transfer(700, day(2026, 1, 6), from: a, to: b)
        let groups = [a, b].map { MortgageGroup(name: $0.name, accountID: $0.id, categoryID: nil) }
        #expect(Mortgages.repaymentsByMonth(groups: groups, transactions: try book.transactions(),
                                            months: [month(2026, 1).start]) == [10_000])
    }
}
