import SwiftUI
import SwiftData

/// How the Transactions list is ordered inside each month.
enum TransactionSort: String, CaseIterable, Identifiable {
    case date, amount, name, category

    var id: String { rawValue }

    var title: String {
        switch self {
        case .date: return "Date"
        case .amount: return "Amount"
        case .name: return "Name"
        case .category: return "Category"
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
        case .date: return ("Newest first", "Oldest first")
        case .amount: return ("Largest first", "Smallest first")
        case .name, .category: return ("A to Z", "Z to A")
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
        return t.isSplit ? t.categoryTitle : (t.category?.fullName ?? "Uncategorized")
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

struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]

    @State private var search = ""
    @State private var editing: MoneyTransaction?
    @State private var showingNew = false
    /// Sorting is remembered between launches; the type filter is not, so nothing stays hidden by surprise.
    @AppStorage("transactionSort") private var sort: TransactionSort = .date
    @AppStorage("transactionSortFlipped") private var flipped = false
    @State private var shownKind: TransactionKind?

    private struct MonthGroup: Identifiable {
        let id: Date
        let items: [MoneyTransaction]
    }

    private var filtered: [MoneyTransaction] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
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
        let sort = sort
        let flipped = flipped
        let oldestMonthFirst = sort == .date && flipped
        let grouped = Dictionary(grouping: filtered) { Stats.month(containing: $0.date).start }
        return grouped
            .map { month, items in
                MonthGroup(id: month, items: items.sorted { flipped ? sort.comesFirst($1, $0) : sort.comesFirst($0, $1) })
            }
            .sorted { oldestMonthFirst ? $0.id < $1.id : $0.id > $1.id }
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
                    Text(kind == .income ? "Income" : kind.title + "s").tag(Optional(kind))
                }
            }
        } label: {
            Image(systemName: shownKind == nil ? "arrow.up.arrow.down.circle" : "arrow.up.arrow.down.circle.fill")
        }
        .accessibilityLabel("Sort and filter")
    }

    /// "Showing expenses only · Show all", when a type filter is on.
    @ViewBuilder
    private var filterNotice: some View {
        if let kind = shownKind {
            HStack {
                Text("Showing \(kind == .income ? "income" : kind.title.lowercased() + "s") only")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Show all") { shownKind = nil }
            }
            .font(.subheadline)
            .listRowBackground(Color.clear)
        }
    }

    var body: some View {
        NavigationStack {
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
                            for index in offsets { context.delete(group.items[index]) }
                            try? context.save()
                        }
                    } header: {
                        let totals = Stats.totals(group.items, in: Stats.month(containing: group.id))
                        HStack {
                            Text(group.id, format: .dateTime.month(.wide).year())
                            Spacer()
                            Text(Money.format(totals.income - totals.expenses, showSign: true))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .searchable(text: $search, prompt: "Search payee, category, note")
            .navigationTitle("Transactions")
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
            .overlay {
                if transactions.isEmpty {
                    ContentUnavailableView("No transactions yet",
                                           systemImage: "list.bullet.rectangle.portrait",
                                           description: Text("Tap + to add your first one."))
                }
            }
            .sheet(item: $editing) { t in
                TransactionEditor(existing: t)
            }
            .fullScreenCover(isPresented: $showingNew) {
                AddTransactionFlow()
            }
        }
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
            return transaction.categoryParts.max { $0.amountMinor < $1.amountMinor }?.category?.colorHex ?? "BFBFBF"
        }
        return transaction.category?.colorHex ?? "BFBFBF"
    }

    private var subtitle: String {
        switch transaction.kind {
        case .transfer:
            return "\(transaction.account?.name ?? "?") → \(transaction.toAccount?.name ?? "?")"
        default:
            let category = transaction.categoryFullName
            return "\(category) · \(transaction.account?.name ?? "No account")"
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
        case .expense: return Theme.ink
        case .transfer: return Theme.slateLight
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            SymbolBadge(symbol: symbol, colorHex: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.displayTitle)
                    .font(.body)
                    .lineLimit(1)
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
                    Text("of \(Money.format(transaction.amountMinor, currency: transaction.account?.currencyCode ?? "NOK")) · \(transaction.date.formatted(.dateTime.day().month(.abbreviated)))")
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
