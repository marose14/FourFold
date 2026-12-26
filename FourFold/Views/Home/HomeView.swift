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

/// Which home page is shown (and which one the dots asked for).
@Observable
final class HomePager {
    var page = 2          // start on "This month", like the prototype
    var requestedPage: Int?
}

/// The dots under the home pages. Only this view reads the current page.
private struct HomePageDots: View {
    let pager: HomePager
    let count: Int

    var body: some View {
        PageDots(count: count, selection: Binding(
            get: { pager.page },
            set: { pager.requestedPage = $0 }))
    }
}

struct HomeView: View {
    @Query(sort: \MoneyTransaction.date) private var transactions: [MoneyTransaction]
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]
    @Query private var bills: [RecurringBill]
    @Query private var budgets: [Budget]
    @Query private var mortgages: [MortgageGroup]
    /// The Difference page counts money paid into mortgages as money spent (its switch).
    @AppStorage("differenceCountsMortgagePayments") private var countsMortgagePayments = true
    /// The This month gauge: count giving or leave it out (see `Stats.totals`).
    @AppStorage(Preferences.homeIncludesGivingKey) private var includeGiving = true

    /// The page shown and the page asked for with the dots. Kept outside the view's own state so that
    /// turning a page redraws only the dots, not every page (which would recalculate their numbers).
    @State private var pager = HomePager()
    /// False until the pages have been scrolled to "This month" on appear.
    @State private var didScrollToStart = false
    @Environment(\.scenePhase) private var scenePhase
    /// The day the pages were last worked out for. The app can stay open for weeks, see `followToday`.
    @State private var today = Calendar.current.startOfDay(for: .now)
    /// First day of the month shown on the "This month" pages; the title lets you pick another.
    @State private var shownMonth = Stats.month(containing: .now).start
    /// The year (or all time) shown on the "Left to give" page.
    @State private var shownYear = YearChoice.thisYear
    /// What the two charts (difference, and income and expenses) show: the last 12 months, or one year.
    @State private var chartChoice = YearChoice.last12Months
    @State private var showingMenu = false
    @State private var newTransaction: NewTransactionRequest?
    /// The bills calendar, opened from the "bills due" warning, starting on this day.
    @State private var billsStartDay: BillsStartDay?

    private let pageCount = 5

    var body: some View {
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
                                    pageView(index)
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
                                if didScrollToStart { pager.page = visible }
                            }
                        }
                        .scrollTargetBehavior(.paging)
                        .scrollIndicators(.hidden)
                    }
                    .frame(maxHeight: .infinity)
                    .onAppear {
                        // Open on "This month" without an animation.
                        scroller.scrollTo(pager.page, anchor: .leading)
                        DispatchQueue.main.async { didScrollToStart = true }
                    }
                    .onChange(of: pager.requestedPage) {
                        guard let requested = pager.requestedPage else { return }
                        withAnimation { scroller.scrollTo(requested, anchor: .leading) }
                        pager.requestedPage = nil
                    }
                }

                HomePageDots(pager: pager, count: pageCount)
                    .padding(.bottom, Spacing.xs)
            }

            ToolbarIconButton(symbol: "line.3.horizontal", accessibilityLabel: L("Menu")) {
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
        .onAppear(perform: followToday)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { followToday() }
        }
        // Midnight passed with the app on the screen.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
            followToday()
        }
    }
}

extension HomeView {
    /// On a new day: "This month" and "This year" move on to the new month and year, and bills due today show up.
    /// Another month or year you picked yourself stays.
    private func followToday() {
        let now = Calendar.current.startOfDay(for: .now)
        guard now != today else { return }
        if shownMonth == Stats.month(containing: today).start { shownMonth = Stats.month(containing: now).start }
        if shownYear == .year(Calendar.current.component(.year, from: today)) { shownYear = .thisYear }
        today = now
    }

    // Each page works out its own numbers, so only the pages on (or next to) the screen do any work,
    // and each reads just the transactions in its own period (`transactions` is sorted by date).
    @ViewBuilder
    fileprivate func pageView(_ index: Int) -> some View {
        switch index {
        case 0:
            let points = chartPoints
            DifferencePage(choice: $chartChoice, points: points,
                           repayments: mortgages.isEmpty ? nil
                               : Mortgages.payments(in: points.map(\.monthStart), groups: mortgages, transactions: transactions),
                           countsRepayments: $countsMortgagePayments,
                           includeGiving: $includeGiving)
        case 1:
            TrendPage(choice: $chartChoice, points: chartPoints,
                      monthlyBudget: Stats.monthlyBudget(budgets), includeGiving: $includeGiving)
        case 2:
            let monthInterval = Stats.month(containing: shownMonth)
            let totals = Stats.totals(Stats.within(transactions, monthInterval), in: monthInterval,
                                      includeGiving: includeGiving)
            let overdueBills = Bills.overdue(bills, transactions: transactions, today: today)
            MonthPage(month: $shownMonth, income: totals.income, expenses: totals.expenses,
                      includeGiving: $includeGiving,
                      billsDue: overdueBills.count,
                      onBillsDue: { billsStartDay = overdueBills.first.map { BillsStartDay(date: $0.date) } }) {
                newTransaction = NewTransactionRequest()
            }
        case 3:
            let monthInterval = Stats.month(containing: shownMonth)
            let monthTransactions = Stats.within(transactions, monthInterval)
            let expenses = monthTransactions.filter { $0.kind == .expense }
            CategoryPage(month: $shownMonth,
                         slices: Stats.expensesByCategory(expenses, in: monthInterval, includeGiving: includeGiving),
                         includeGiving: $includeGiving,
                         expenses: expenses) { parent in
                Stats.expensesBySubcategory(of: parent, expenses, in: monthInterval, includeGiving: includeGiving)
            }
        default:
            GivingPage(choice: $shownYear, summary: givingSummary) {
                let givingCategory = categories.first { $0.isGiving && $0.parent == nil && !$0.isArchived }
                newTransaction = NewTransactionRequest(category: givingCategory)
            }
        }
    }

    private var chartPoints: [MonthPoint] {
        if case .year(let year) = chartChoice {
            return Stats.months(ofYear: year, sorted: transactions, includeGiving: includeGiving)
        }
        return Stats.lastMonths(12, sorted: transactions, now: today, includeGiving: includeGiving)
    }

    private var givingSummary: Giving.Summary {
        switch shownYear {
        case .allTime, .last12Months:
            return Giving.summary(transactions)
        case .year(let year):
            let start = Calendar.current.date(from: DateComponents(year: year)) ?? .now
            let interval = Stats.year(containing: start)
            return Giving.summary(Stats.within(transactions, interval), in: interval)
        }
    }
}

#Preview {
    HomeView()
        .background(Theme.background)
        .modelContainer(Persistence.preview)
}
