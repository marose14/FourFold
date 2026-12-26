import SwiftUI
import SwiftData

/// Tab 4: budgets and the category list.
struct BudgetsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Budget.createdAt) private var budgets: [Budget]
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]
    @Query private var transactions: [MoneyTransaction]

    @State private var editingBudget: Budget?
    @State private var addingBudget = false
    @State private var addingCategory: NewCategoryRequest?
    @State private var openedCategory: MoneyCategory?
    @State private var editingCategory: MoneyCategory?
    @State private var deletingCategory: MoneyCategory?
    @State private var addingDestination = false
    @State private var destinationName = ""
    /// Show archived budgets and categories (dimmed). Off by default, like on Accounts.
    @State private var showArchived = false
    /// Also decides the order everywhere you choose a category (see `SortedCategories`).
    @AppStorage(CategorySort.key) private var sort: CategorySort = .standard

    private var visibleBudgets: [Budget] {
        budgets.filter { showArchived || !$0.isArchived }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sort) {
                ForEach(CategorySort.allCases) { option in
                    Label(option.title, systemImage: option.symbol).tag(option)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down.circle")
        }
        .accessibilityLabel("Sort categories")
    }

    var body: some View {
        let categories = sort.sorted(categories) { CategorySort.counts(in: transactions) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    RowBox {
                        Text("Budgets")
                    } content: {
                        if budgets.isEmpty {
                            Text("No budgets yet").foregroundStyle(.secondary).boxRow(divider: true)
                        } else if visibleBudgets.isEmpty {
                            Text("All budgets are archived").foregroundStyle(.secondary).boxRow(divider: true)
                        }
                        ForEach(visibleBudgets) { budget in
                            Button {
                                editingBudget = budget
                            } label: {
                                BudgetRow(budget: budget, spent: Stats.spent(on: budget, transactions))
                                    .opacity(budget.isArchived ? 0.45 : 1)
                                    .boxRow(divider: true)
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            addingBudget = true
                        } label: {
                            Label("Add budget", systemImage: "plus").boxRow()
                        }
                    }

                    categorySection(.expense, title: L("Expense categories"), categories)
                    categorySection(.income, title: L("Income categories"), categories)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, Spacing.s)
            }
            .background(Theme.background)
            .navigationTitle(L("Budgets"))   // L: an open page's heading follows a change of language
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HamburgerMenu {
                        Button(L("New travel destination"), systemImage: "airplane") {
                            destinationName = ""
                            addingDestination = true
                        }
                        Toggle(isOn: $showArchived) {
                            Label("Show archived", systemImage: "archivebox")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { sortMenu }
            }
            .sheet(item: $editingBudget) { b in
                BudgetEditor(existing: b)
            }
            .sheet(isPresented: $addingBudget) {
                BudgetEditor()
            }
            .sheet(item: $addingCategory) { request in
                CategoryEditor(kind: request.kind, parent: request.parent)
            }
            .sheet(item: $editingCategory) { category in
                CategoryEditor(existing: category)
            }
            .confirmsDeleting($deletingCategory)
            .alert(L("New travel destination"), isPresented: $addingDestination) {
                TextField(L("Name, e.g. England 2026"), text: $destinationName)
                Button(L("Cancel"), role: .cancel) {}
                Button(L("Add"), action: addDestination)
                    .disabled(destinationName.trimmingCharacters(in: .whitespaces).isEmpty)
            } message: {
                Text(L("Makes a category for the trip, with sub-categories for transport, food, gifts and more."))
            }
            .navigationDestination(item: $openedCategory) { category in
                CategoryView(category: category, showArchived: showArchived)
            }
        }
    }

    private func addDestination() {
        let name = destinationName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        openedCategory = SeedData.insertTravelDestination(named: name, into: context)
    }

    private func categorySection(_ kind: CategoryKind, title: String, _ categories: [MoneyCategory]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            RowBoxHeader { Text(title) }
            CategoryGrid(categories: categories.filter {
                $0.kind == kind && $0.parent == nil && (showArchived || !$0.isArchived)
            }, onEdit: { editingCategory = $0 }, onDelete: { deletingCategory = $0 }) { category in
                openedCategory = category
            } onAdd: {
                addingCategory = NewCategoryRequest(kind: kind)
            }
        }
    }
}

/// Asks for the "new category" sheet, optionally inside a parent category.
struct NewCategoryRequest: Identifiable {
    let id = UUID()
    var kind: CategoryKind
    var parent: MoneyCategory? = nil
}

// MARK: - Category grid

/// Categories as coloured circles, three per row, ending with an "Add new" circle.
struct CategoryGrid: View {
    let categories: [MoneyCategory]
    /// Show how many sub-categories each circle has.
    var showsBadges: Bool = true
    /// The chosen categories, shown with a border.
    var selectedIDs: Set<UUID> = []
    /// The text on the last circle.
    var addTitle: String = L("Add new")
    /// With these, holding a circle shows a menu, and it can be dragged to another place. Not inside a `List` (see `RowBox`).
    var onEdit: ((MoneyCategory) -> Void)? = nil
    var onDelete: ((MoneyCategory) -> Void)? = nil
    var onSelect: (MoneyCategory) -> Void
    var onAdd: () -> Void

    @Environment(\.modelContext) private var context
    @AppStorage(CategorySort.key) private var sort: CategorySort = .standard

    /// Only your own order can be changed; the other ones decide the places themselves.
    private var onMove: ((MoneyCategory, MoneyCategory) -> Void)? {
        guard onEdit != nil, sort == .standard else { return nil }
        return { category, target in
            let all = FetchDescriptor<MoneyCategory>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.name)])
            context.move(category, to: target, in: (try? context.fetch(all)) ?? [])
        }
    }

    var body: some View {
        TileSection(title: nil, items: categories, onMove: onMove) { category in
            circle(for: category)
        } trailing: {
            Button(action: onAdd) {
                CircleTile(symbol: "plus", title: addTitle, colorHex: Theme.beigeHex)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Add category")
        }
    }

    @ViewBuilder
    private func circle(for category: MoneyCategory) -> some View {
        let button = Button {
            onSelect(category)
        } label: {
            CircleTile(symbol: category.symbol,
                       title: category.name,
                       colorHex: category.colorHex,
                       badge: showsBadges ? category.children?.count : nil,
                       dimmed: category.isArchived,
                       isSelected: selectedIDs.contains(category.id))
        }
        .buttonStyle(PressableStyle())

        if let onEdit, let onDelete {
            button
                .tileOutline(Circle())
                .contextMenu {
                    Button(L("Edit"), systemImage: "pencil") { onEdit(category) }
                    Button(category.isArchived ? L("Unarchive") : L("Archive"), systemImage: "archivebox") {
                        category.isArchived.toggle()
                        context.saveOrWarn()
                    }
                    if sort != .standard {
                        Button(L("Sort by Default to move"), systemImage: "arrow.up.and.down.and.arrow.left.and.right") {
                            withAnimation { sort = .standard }
                        }
                    }
                    Button(L("Delete"), systemImage: "trash", role: .destructive) { onDelete(category) }
                }
        } else {
            button
        }
    }
}

extension View {
    /// Asks before deleting the category, when there is one.
    func confirmsDeleting(_ category: Binding<MoneyCategory?>) -> some View {
        modifier(DeleteCategoryDialog(category: category))
    }
}

private struct DeleteCategoryDialog: ViewModifier {
    @Binding var category: MoneyCategory?
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content.confirmationDialog(L("Delete \(category?.name ?? "")?"),
                                   isPresented: Binding(get: { category != nil }, set: { if !$0 { category = nil } }),
                                   titleVisibility: .visible) {
            Button(L("Delete"), role: .destructive) {
                let target = category
                category = nil
                if let target { context.remove(target) }
                context.saveOrWarn()
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Transactions in this category become uncategorized. Sub-categories and budgets for it are deleted."))
        }
    }
}

struct BudgetRow: View {
    let budget: Budget
    let spent: Int

    var body: some View {
        let over = spent > budget.amountMinor
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let c = budget.category {
                    SymbolBadge(symbol: c.symbol, colorHex: c.colorHex, size: 26)
                }
                Text(budget.name)
                Spacer()
                Text("\(Money.format(spent)) of \(Money.format(budget.amountMinor))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(over ? Theme.expenseText : Color.secondary)
            }
            ProgressView(value: Double(max(min(spent, budget.amountMinor), 0)), total: Double(max(budget.amountMinor, 1)))
                .tint(over ? Theme.expenseArc : Theme.incomeArc)
            Text(budget.period == .monthly ? "This month" : "This year")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
