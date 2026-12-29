import SwiftUI
import SwiftData

/// How the Transactions list is ordered inside each month.
enum TransactionSort: String, CaseIterable, Identifiable {
    case date, amount, name, category

    var id: String { rawValue }

    var title: String {
        switch self {
        case .date: return L("Date")
        case .amount: return L("Amount")
        case .name: return L("Name")
        case .category: return L("Category")
        }
    }

    var symbol: String {
        switch self {
        case .date: return "calendar"
        case .amount: return "banknote"
        case .name: return "textformat"
        case .category: return "square.grid.2x2"
        }
    }

    /// The usual order (e.g. newest first) and the flipped one.
    var orderTitles: (usual: String, flipped: String) {
        switch self {
        case .date: return (L("Newest first"), L("Oldest first"))
        case .amount: return (L("Largest first"), L("Smallest first"))
        case .name, .category: return (L("A to Z"), L("Z to A"))
        }
    }

    /// Whether `a` comes before `b` in the usual order. Ties go newest first.
    func comesFirst(_ a: MoneyTransaction, _ b: MoneyTransaction) -> Bool {
        func newer() -> Bool { (a.date, a.createdAt) > (b.date, b.createdAt) }
        switch self {
        case .date:
            return newer()
        case .amount:
            return a.amountMinor != b.amountMinor ? a.amountMinor > b.amountMinor : newer()
        case .name:
            return Self.compare(a.displayTitle, b.displayTitle) ?? newer()
        case .category:
            return Self.compare(Self.categoryName(a), Self.categoryName(b)) ?? newer()
        }
    }

    private static func categoryName(_ t: MoneyTransaction) -> String {
        if t.kind == .transfer { return TransactionKind.transfer.title }
        return t.isSplit ? t.categoryTitle : (t.category?.fullName ?? L("Uncategorized"))
    }

    /// true / false when the names differ, nil when they are the same.
    private static func compare(_ a: String, _ b: String) -> Bool? {
        switch a.localizedStandardCompare(b) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return nil
        }
    }
}

/// Which transactions the list fetches: a run of whole months, so each month's total stays right.
private enum TransactionWindow: Hashable {
    /// From this day on (newest months first).
    case since(Date)
    /// Before this day (oldest months first).
    case before(Date)
}

struct TransactionsView: View {
    @Environment(\.modelContext) private var context

    /// What is typed in the search field, and the same text a moment after typing stops.
    /// Searching reads every transaction, so it waits for a pause instead of running on each key.
    @State private var search = ""
    @State private var appliedSearch = ""
    @State private var showingNew = false
    /// Sorting is remembered between launches; the type filter is not, so nothing stays hidden by surprise.
    @AppStorage("transactionSort") private var sort: TransactionSort = .date
    @AppStorage("transactionSortFlipped") private var flipped = false
    @State private var shownKind: TransactionKind?
    /// How many months the list holds. Only these are fetched; scrolling to the end fetches more.
    @State private var monthsShown = TransactionsView.firstMonths

    private static let firstMonths = 6
    private static let moreMonths = 12

    private var query: String {
        appliedSearch.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// The months to fetch. A search looks through everything.
    private var window: TransactionWindow? {
        guard query.isEmpty else { return nil }
        let calendar = Stats.calendar
        if sort == .date && flipped {
            // Oldest first: start from the month of the oldest transaction.
            var oldest = FetchDescriptor<MoneyTransaction>(sortBy: [SortDescriptor(\.date)])
            oldest.fetchLimit = 1
            guard let first = (try? context.fetch(oldest))?.first else { return nil }
            let start = Stats.month(containing: first.date).start
            return calendar.date(byAdding: .month, value: monthsShown, to: start).map(TransactionWindow.before)
        }
        let thisMonth = Stats.month(containing: .now).start
        return calendar.date(byAdding: .month, value: -(monthsShown - 1), to: thisMonth).map(TransactionWindow.since)
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: Binding(get: { sort }, set: { sort = $0; flipped = false })) {
                ForEach(TransactionSort.allCases) { option in
                    Label(option.title, systemImage: option.symbol).tag(option)
                }
            }
            Picker("Order", selection: $flipped) {
                Text(sort.orderTitles.usual).tag(false)
                Text(sort.orderTitles.flipped).tag(true)
            }
            Picker("Show", selection: $shownKind) {
                Text("All").tag(TransactionKind?.none)
                ForEach(TransactionKind.allCases) { kind in
                    Text(kind.pluralTitle).tag(Optional(kind))
                }
            }
        } label: {
            Image(systemName: shownKind == nil ? "arrow.up.arrow.down.circle" : "arrow.up.arrow.down.circle.fill")
        }
        .accessibilityLabel("Sort and filter")
    }

    var body: some View {
        NavigationStack {
            TransactionList(window: window, query: query, sort: sort, flipped: flipped, shownKind: $shownKind) {
                monthsShown += Self.moreMonths
            }
            .searchable(text: $search, prompt: "Search payee, category, note")
            .task(id: search) {
                // Clearing the field shows the list again at once; typing waits for a short pause.
                if !search.isEmpty {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                }
                appliedSearch = search
            }
            .onChange(of: sort) { monthsShown = Self.firstMonths }
            .onChange(of: flipped) { monthsShown = Self.firstMonths }
            .navigationTitle(L("Transactions"))   // L: an open page's heading follows a change of language
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    sortMenu
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingNew = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add transaction")
                }
            }
            .fullScreenCover(isPresented: $showingNew) {
                AddTransactionFlow()
            }
        }
    }
}

/// The list itself. It fetches only the transactions in `window`, so years of history aren't
/// loaded until you scroll down to them.
private struct TransactionList: View {
    @Environment(\.modelContext) private var context
    @Query private var transactions: [MoneyTransaction]

    let window: TransactionWindow?
    let query: String
    let sort: TransactionSort
    let flipped: Bool
    @Binding var shownKind: TransactionKind?
    var onShowMore: () -> Void

    @State private var editing: MoneyTransaction?

    init(window: TransactionWindow?, query: String, sort: TransactionSort, flipped: Bool,
         shownKind: Binding<TransactionKind?>, onShowMore: @escaping () -> Void) {
        self.window = window
        self.query = query
        self.sort = sort
        self.flipped = flipped
        self._shownKind = shownKind
        self.onShowMore = onShowMore
        // Always newest first here; months are put in the order asked for afterwards.
        let newestFirst = [SortDescriptor(\MoneyTransaction.date, order: .reverse)]
        switch window {
        case .since(let start):
            _transactions = Query(filter: #Predicate { $0.date >= start }, sort: newestFirst)
        case .before(let end):
            _transactions = Query(filter: #Predicate { $0.date < end }, sort: newestFirst)
        case nil:
            _transactions = Query(sort: newestFirst)
        }
    }

    private struct MonthGroup: Identifiable {
        let id: Date
        let items: [MoneyTransaction]
    }

    private var filtered: [MoneyTransaction] {
        let ofKind = shownKind.map { kind in transactions.filter { $0.kind == kind } } ?? transactions
        guard !query.isEmpty else { return ofKind }
        return ofKind.filter { t in
            t.payee.lowercased().contains(query)
            || t.note.lowercased().contains(query)
            || t.categoryParts.contains { $0.category?.fullName.lowercased().contains(query) ?? false }
            || (t.account?.name.lowercased().contains(query) ?? false)
        }
    }

    /// One section per month; `sort` orders the transactions inside each month.
    /// Months run newest first, except "Date, oldest first", which runs oldest first.
    private var groups: [MonthGroup] {
        // The transactions come newest first, so each month's are next to each other:
        // one pass splits them, working out a month only when the date leaves the current one.
        var groups: [MonthGroup] = []
        var month: DateInterval?
        var items: [MoneyTransaction] = []
        func flush() {
            guard let month, !items.isEmpty else { return }
            let sort = sort, flipped = flipped
            groups.append(MonthGroup(id: month.start,
                                     items: items.sorted { flipped ? sort.comesFirst($1, $0) : sort.comesFirst($0, $1) }))
        }
        for t in filtered {
            if let current = month, Stats.isInside(t.date, current) {
                items.append(t)
            } else {
                flush()
                month = Stats.month(containing: t.date)
                items = [t]
            }
        }
        flush()
        return sort == .date && flipped ? groups.reversed() : groups
    }

    /// Whether there are transactions outside the window, to fetch when the list reaches its end.
    private var hasMore: Bool {
        var descriptor: FetchDescriptor<MoneyTransaction>
        switch window {
        case .since(let start): descriptor = FetchDescriptor(predicate: #Predicate { $0.date < start })
        case .before(let end): descriptor = FetchDescriptor(predicate: #Predicate { $0.date >= end })
        case nil: return false
        }
        descriptor.fetchLimit = 1
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    /// Oldest first, the list grows towards newer months.
    private var showsLaterMonths: Bool {
        if case .before = window { return true }
        return false
    }

    /// "Showing expenses only · Show all", when a type filter is on.
    @ViewBuilder
    private var filterNotice: some View {
        if let kind = shownKind {
            HStack {
                Text("Showing \(kind.pluralTitle.lowercased()) only")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Show all") { shownKind = nil }
            }
            .font(.subheadline)
            .listRowBackground(Color.clear)
        }
    }

    var body: some View {
        let hasMore = hasMore
        List {
            filterNotice
            ForEach(groups) { group in
                Section {
                    ForEach(group.items) { t in
                        Button {
                            editing = t
                        } label: {
                            TransactionRow(transaction: t)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        for index in offsets { context.remove(group.items[index]) }
                        context.saveOrWarn()
                    }
                } header: {
                    let totals = Stats.totals(group.items, in: Stats.month(containing: group.id))
                    HStack {
                        Text(group.id.heading(.dateTime.month(.wide).year()))
                        Spacer()
                        Text(Money.format(totals.income - totals.expenses, showSign: true))
                    }
                }
            }
            if hasMore {
                // Reaching the end of the list fetches more months; the button is there in case it doesn't.
                Button(showsLaterMonths ? "Show later months" : "Show earlier months") {
                    onShowMore()
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .onAppear(perform: onShowMore)
                // A new row for each window, so it asks again if it is still on screen after more were fetched.
                .id(window)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .overlay {
            if transactions.isEmpty && !hasMore && query.isEmpty {
                ContentUnavailableView("No transactions yet",
                                       systemImage: "list.bullet.rectangle.portrait",
                                       description: Text("Tap + to add your first one."))
            }
        }
        .opensTransaction($editing)
    }
}

struct TransactionRow: View {
    let transaction: MoneyTransaction
    /// When shown inside an account, amounts are signed from that account's point of view.
    var perspective: Account? = nil
    /// Show only this much of a split expense (e.g. its Groceries part), with the full amount under it.
    var partAmount: Int? = nil

    private var symbol: String {
        switch transaction.kind {
        case .transfer: return "arrow.left.arrow.right"
        default:
            if transaction.isSplit { return "square.split.2x2.fill" }
            return transaction.category?.symbol ?? "questionmark"
        }
    }

    /// A split transaction takes the colour of its largest part.
    private var color: String {
        if transaction.kind == .transfer { return "8A9EA8" }
        if transaction.isSplit {
            return transaction.categoryParts.max { abs($0.amountMinor) < abs($1.amountMinor) }?.category?.colorHex ?? "BFBFBF"
        }
        return transaction.category?.colorHex ?? "BFBFBF"
    }

    private var subtitle: String {
        switch transaction.kind {
        case .transfer:
            return "\(transaction.account?.name ?? "?") → \(transaction.toAccount?.name ?? "?")"
        default:
            var category = transaction.categoryFullName
            if transaction.kind == .expense, transaction.movedMinor != 0, let owed = transaction.toAccount {
                category = transaction.spentMinor == 0 ? owed.name : "\(category) & \(owed.name)"
            }
            return "\(category) · \(transaction.account?.name ?? L("No account"))"
        }
    }

    private var amountText: String {
        let currency = transaction.account?.currencyCode ?? "NOK"
        if let perspective {
            return Money.format(transaction.signedAmount(for: perspective), currency: currency, decimals: true, showSign: true)
        }
        if let partAmount {
            return Money.format(-partAmount, currency: currency, decimals: true, showSign: true)
        }
        switch transaction.kind {
        case .expense: return Money.format(-transaction.amountMinor, currency: currency, decimals: true, showSign: true)
        case .income: return Money.format(transaction.amountMinor, currency: currency, decimals: true, showSign: true)
        case .transfer: return Money.format(transaction.amountMinor, currency: currency, decimals: true)
        }
    }

    private var amountColor: Color {
        if let perspective {
            return transaction.signedAmount(for: perspective) >= 0 ? Theme.incomeArc : Theme.ink
        }
        switch transaction.kind {
        case .income: return Theme.incomeArc
        case .expense: return transaction.isMoneyBack ? Theme.incomeArc : Theme.ink
        case .transfer: return Theme.slateLight
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            SymbolBadge(symbol: symbol, colorHex: color)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(transaction.displayTitle)
                        .font(.body)
                        .lineLimit(1)
                    if transaction.receipt != nil {
                        Image(systemName: "paperclip")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Has receipt")
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(amountText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(amountColor)
                if let partAmount, partAmount != transaction.amountMinor {
                    Text("of \(Money.format(transaction.amountMinor, currency: transaction.account?.currencyCode ?? "NOK")) · \(transaction.date.text(.dateTime.day().month(.abbreviated)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(transaction.date, format: .dateTime.day().month(.abbreviated))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
    }
}
