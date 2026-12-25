import SwiftUI
import SwiftData

/// One category: its sub-categories as circles, with one to add more, then its transactions month by month.
/// A category with sub-categories lists theirs too. "Edit" opens the category's editor.
struct CategoryView: View {
    let category: MoneyCategory
    /// Same setting as the Budgets tab's "Show archived".
    var showArchived = false

    @Environment(\.dismiss) private var dismiss
    @SortedCategories() private var categories: [MoneyCategory]
    /// Only transactions from this day on are fetched; scrolling to the end moves it back.
    @State private var start = CategoryHistory.firstStart()
    @State private var openedCategory: MoneyCategory?
    @State private var editingCategory: MoneyCategory?
    @State private var deletingChild: MoneyCategory?
    @State private var addingCategory: NewCategoryRequest?

    /// The category was deleted in its editor, so there is nothing left to read from it.
    private var isGone: Bool { category.isDeleted || category.modelContext == nil }

    var body: some View {
        Group {
            if isGone {
                Theme.background.ignoresSafeArea()
            } else {
                page
            }
        }
        .sheet(item: $editingCategory, onDismiss: { if isGone { dismiss() } }) { c in
            CategoryEditor(existing: c)
        }
        .confirmsDeleting($deletingChild)
        .sheet(item: $addingCategory) { request in
            CategoryEditor(kind: request.kind, parent: request.parent)
        }
        .navigationDestination(item: $openedCategory) { child in
            CategoryView(category: child, showArchived: showArchived)
        }
    }

    private var page: some View {
        CategoryTransactionList(ids: CategoryHistory.ids(of: category), start: $start) {
            // A sub-category can't have its own.
            if category.parent == nil {
                CategoryGrid(categories: children,
                             addTitle: children.isEmpty ? L("Add new subcategory") : L("Add new"),
                             onEdit: { editingCategory = $0 }, onDelete: { deletingChild = $0 }) { child in
                    openedCategory = child
                } onAdd: {
                    addingCategory = NewCategoryRequest(kind: category.kind, parent: category)
                }
            }
        }
        .navigationTitle(category.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { editingCategory = category }
            }
        }
    }

    private var children: [MoneyCategory] {
        categories.filter { $0.parent?.id == category.id && (showArchived || !$0.isArchived) }
    }
}

/// The category's transactions from `start` on, newest first, with `header` above them.
/// Older ones are fetched when the list reaches its end.
private struct CategoryTransactionList<Header: View>: View {
    @Environment(\.modelContext) private var context
    @Query private var transactions: [MoneyTransaction]
    @Query private var splits: [CategorySplit]

    private let ids: [UUID]
    @Binding private var start: Date
    private let header: Header

    @State private var editing: MoneyTransaction?

    init(ids: [UUID], start: Binding<Date>, @ViewBuilder header: () -> Header) {
        self.ids = ids
        self._start = start
        self.header = header()
        _transactions = Query(CategoryHistory.transactions(in: ids, from: start.wrappedValue))
        _splits = Query(CategoryHistory.splits(in: ids))
    }

    var body: some View {
        let months = CategoryHistory.months(in: ids, transactions: transactions, splits: splits, from: start)
        let earlier = CategoryHistory.earlierStart(in: ids, splits: splits, before: start, context: context)
        ScrollView {
            LazyVStack(spacing: Spacing.l) {
                header
                ForEach(months) { month in
                    RowBox {
                        HStack {
                            Text(month.id.heading(.dateTime.month(.wide).year()))
                            Spacer()
                            Text(Money.format(month.total, showSign: true))
                        }
                    } content: {
                        ForEach(month.entries) { entry in
                            Button {
                                editing = entry.transaction
                            } label: {
                                TransactionRow(transaction: entry.transaction,
                                               partAmount: entry.transaction.kind == .expense ? entry.amount : nil)
                                    .boxRow(divider: entry.id != month.entries.last?.id)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let earlier {
                    // Reaching the end of the list fetches more months; the button is there in case it doesn't.
                    Button("Show earlier months") { start = earlier }
                        .frame(maxWidth: .infinity)
                        .onAppear { start = earlier }
                        // A new row each time, so it asks again if it is still on screen after more were fetched.
                        .id(earlier)
                } else if months.isEmpty {
                    RowBox { Text("No transactions yet").foregroundStyle(.secondary).boxRow() }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, Spacing.s)
        }
        .background(Theme.background)
        .sheet(item: $editing) { t in
            TransactionEditor(existing: t)
        }
    }
}

/// Finds a category's transactions (its sub-categories' included), a run of whole months at a time.
enum CategoryHistory {
    /// A transaction and how much of it is in the category (less than all of it when it is split).
    struct Entry: Identifiable {
        let transaction: MoneyTransaction
        let amount: Int
        var id: UUID { transaction.id }
    }

    struct Month: Identifiable {
        /// The first day of the month.
        let id: Date
        let entries: [Entry]
        /// Money in minus money out.
        var total: Int {
            entries.reduce(0) { $0 + ($1.transaction.kind == .income ? $1.amount : -$1.amount) }
        }
    }

    /// The category and its sub-categories. Searches use this list, written with `flatMap`:
    /// iOS 17 crashes on looking up a category's parent in one.
    static func ids(of category: MoneyCategory) -> [UUID] {
        [category.id] + (category.children ?? []).map(\.id)
    }

    /// The list starts with the last six months.
    static func firstStart(now: Date = .now) -> Date {
        monthStart(5, before: now)
    }

    /// The transactions put wholly in the category, from `start` on.
    static func transactions(in ids: [UUID], from start: Date) -> FetchDescriptor<MoneyTransaction> {
        return FetchDescriptor(
            predicate: #Predicate { $0.date >= start && $0.category.flatMap { ids.contains($0.id) } == true },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
    }

    /// The parts of split transactions that are in the category.
    static func splits(in ids: [UUID]) -> FetchDescriptor<CategorySplit> {
        var descriptor = FetchDescriptor<CategorySplit>(
            predicate: #Predicate { $0.category.flatMap { ids.contains($0.id) } == true })
        descriptor.relationshipKeyPathsForPrefetching = [\.transaction]
        return descriptor
    }

    /// One group per month, newest first.
    static func months(in ids: [UUID], transactions: [MoneyTransaction], splits: [CategorySplit],
                       from start: Date) -> [Month] {
        var found: [UUID: MoneyTransaction] = [:]
        for t in transactions { found[t.id] = t }
        for t in splits.compactMap(\.transaction) where t.date >= start { found[t.id] = t }

        let entries = found.values
            .filter { $0.kind != .transfer }
            .map { t in
                Entry(transaction: t, amount: t.categoryParts
                    .filter { $0.category.map { ids.contains($0.id) } ?? false }
                    .reduce(0) { $0 + $1.amountMinor })
            }
        return Dictionary(grouping: entries) { Stats.month(containing: $0.transaction.date).start }
            .map { month, entries in
                Month(id: month, entries: entries.sorted {
                    ($0.transaction.date, $0.transaction.createdAt, $0.id.uuidString)
                        > ($1.transaction.date, $1.transaction.createdAt, $1.id.uuidString)
                })
            }
            .sorted { $0.id > $1.id }
    }

    /// Where the list should start to show a year more, counted from the newest transaction not shown yet,
    /// so a long time without any is skipped. Nil when everything is shown.
    static func earlierStart(in ids: [UUID], splits: [CategorySplit], before start: Date,
                             context: ModelContext) -> Date? {
        var newest = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate { $0.date < start && $0.category.flatMap { ids.contains($0.id) } == true },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        newest.fetchLimit = 1
        let whole = (try? context.fetch(newest))?.first?.date
        let split = splits.compactMap { $0.transaction?.date }.filter { $0 < start }.max()
        return [whole, split].compactMap { $0 }.max().map { monthStart(11, before: $0) }
    }

    private static func monthStart(_ count: Int, before date: Date) -> Date {
        let month = Stats.month(containing: date).start
        return Stats.calendar.date(byAdding: .month, value: -count, to: month) ?? month
    }
}
