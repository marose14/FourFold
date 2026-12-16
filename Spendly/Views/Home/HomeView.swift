import SwiftUI
import SwiftData

/// Asks the home screen to open the "new transaction" sheet, optionally with a category pre-selected.
struct NewTransactionRequest: Identifiable {
    let id = UUID()
    var category: MoneyCategory? = nil
}

/// Opens the bills calendar on a given day.
struct BillsStartDay: Identifiable {
    let id = UUID()
    let date: Date
}

struct HomeView: View {
    @Query(sort: \MoneyTransaction.date) private var transactions: [MoneyTransaction]
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]
    @Query private var bills: [RecurringBill]
    @Query private var budgets: [Budget]
    /// The This month gauge: count giving or leave it out (see `Stats.totals`).
    @AppStorage(Preferences.homeIncludesGivingKey) private var includeGiving = true

    @State private var page = 2          // start on "This month", like the prototype
    /// A page asked for with the dots; the scroll view scrolls there.
    @State private var requestedPage: Int?
    /// False until the pages have been scrolled to "This month" on appear.
    @State private var didScrollToStart = false
    /// First day of the month shown on the "This month" pages; the title lets you pick another.
    @State private var shownMonth = Stats.month(containing: .now).start
    /// The year (or all time) shown on the "Left to give" page.
    @State private var shownYear = YearChoice.thisYear
    @State private var showingMenu = false
    @State private var newTransaction: NewTransactionRequest?
    /// The bills calendar, opened from the "bills due" warning, starting on this day.
    @State private var billsStartDay: BillsStartDay?

    private let pageCount = 5

    var body: some View {
        let monthInterval = Stats.month(containing: shownMonth)
        let totals = Stats.totals(transactions, in: monthInterval, includeGiving: includeGiving)
        let givingSummary: Giving.Summary = {
            switch shownYear {
            case .allTime:
                return Giving.summary(transactions)
            case .year(let year):
                let start = Calendar.current.date(from: DateComponents(year: year)) ?? .now
                return Giving.summary(transactions, in: Stats.year(containing: start))
            }
        }()
        let givingCategory = categories.first { $0.isGiving && $0.parent == nil && !$0.isArchived }
        let overdueBills = Bills.overdue(bills, transactions: transactions)

        // The pages fill the screen; each page's title sits in the top row, level with the ☰ button.
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                // A paging scroll view instead of a page-style TabView: the TabView sometimes ignored
                // a tap on a dot (it moved the dot but not the page). The dots follow where the
                // scroll view really is, so they can never disagree with the page shown.
                ScrollViewReader { scroller in
                    GeometryReader { outer in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 0) {
                                ForEach(0..<pageCount, id: \.self) { index in
                                    pageView(index,
                                             overdueBills: overdueBills,
                                             monthInterval: monthInterval,
                                             totals: totals,
                                             givingSummary: givingSummary,
                                             givingCategory: givingCategory)
                                        .containerRelativeFrame([.horizontal, .vertical])
                                        .id(index)
                                }
                            }
                            .scrollTargetLayout()
                            .onGeometryChange(for: Int.self) { proxy in
                                let width = max(outer.size.width, 1)
                                let offset = -proxy.frame(in: .scrollView(axis: .horizontal)).minX
                                return min(max(Int((offset / width).rounded()), 0), pageCount - 1)
                            } action: { visible in
                                if didScrollToStart { page = visible }
                            }
                        }
                        .scrollTargetBehavior(.paging)
                        .scrollIndicators(.hidden)
                    }
                    .frame(maxHeight: .infinity)
                    .onAppear {
                        // Open on "This month" without an animation.
                        scroller.scrollTo(page, anchor: .leading)
                        DispatchQueue.main.async { didScrollToStart = true }
                    }
                    .onChange(of: requestedPage) {
                        guard let requestedPage else { return }
                        withAnimation { scroller.scrollTo(requestedPage, anchor: .leading) }
                        self.requestedPage = nil
                    }
                }

                PageDots(count: pageCount, selection: Binding(
                    get: { page },
                    set: { requestedPage = $0 }))
                    .padding(.bottom, Spacing.xs)
            }

            ToolbarIconButton(symbol: "line.3.horizontal", accessibilityLabel: "Menu") {
                showingMenu = true
            }
            .padding(.leading, Spacing.xs)
        }
        .sheet(isPresented: $showingMenu) {
            MenuView()
        }
        .sheet(item: $billsStartDay) { start in
            NavigationStack {
                BillsView(startDay: start.date, showsDoneButton: true)
            }
        }
        .fullScreenCover(item: $newTransaction) { request in
            AddTransactionFlow(presetCategory: request.category)
        }
    }
}

extension HomeView {
    @ViewBuilder
    fileprivate func pageView(_ index: Int,
                              overdueBills: [Bills.Due],
                              monthInterval: DateInterval,
                              totals: (income: Int, expenses: Int),
                              givingSummary: Giving.Summary,
                              givingCategory: MoneyCategory?) -> some View {
        switch index {
        case 0:
            DifferencePage(points: Stats.lastMonths(12, transactions, includeGiving: includeGiving),
                           includeGiving: $includeGiving)
        case 1:
            TrendPage(points: Stats.lastMonths(12, transactions, includeGiving: includeGiving),
                      monthlyBudget: Stats.monthlyBudget(budgets), includeGiving: $includeGiving)
        case 2:
            MonthPage(month: $shownMonth, income: totals.income, expenses: totals.expenses,
                      includeGiving: $includeGiving,
                      billsDue: overdueBills.count,
                      onBillsDue: { billsStartDay = overdueBills.first.map { BillsStartDay(date: $0.date) } }) {
                newTransaction = NewTransactionRequest()
            }
        case 3:
            CategoryPage(month: $shownMonth,
                         slices: Stats.expensesByCategory(transactions, in: monthInterval, includeGiving: includeGiving),
                         includeGiving: $includeGiving,
                         expenses: transactions.filter { $0.kind == .expense && Stats.isInside($0.date, monthInterval) }) { parent in
                Stats.expensesBySubcategory(of: parent, transactions, in: monthInterval, includeGiving: includeGiving)
            }
        default:
            GivingPage(choice: $shownYear, summary: givingSummary) {
                newTransaction = NewTransactionRequest(category: givingCategory)
            }
        }
    }
}

#Preview {
    HomeView()
        .background(Theme.background)
        .modelContainer(Persistence.preview)
}
