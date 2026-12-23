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
    @State private var editingCategory: MoneyCategory?
    @State private var addingCategory: NewCategoryRequest?
    @State private var openedCategory: MoneyCategory?
    @State private var addingDestination = false
    @State private var destinationName = ""
    /// Show archived budgets and categories (dimmed). Off by default, like on Accounts.
    @State private var showArchived = false

    private var visibleBudgets: [Budget] {
        budgets.filter { showArchived || !$0.isArchived }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if budgets.isEmpty {
                        Text("No budgets yet").foregroundStyle(.secondary)
                    } else if visibleBudgets.isEmpty {
                        Text("All budgets are archived").foregroundStyle(.secondary)
                    }
                    ForEach(visibleBudgets) { budget in
                        Button {
                            editingBudget = budget
                        } label: {
                            BudgetRow(budget: budget, spent: Stats.spent(on: budget, transactions))
                                .opacity(budget.isArchived ? 0.45 : 1)
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        addingBudget = true
                    } label: {
                        Label("Add budget", systemImage: "plus")
                    }
                } header: {
                    Text("Budgets")
                }

                categorySection(.expense, title: L("Expense categories"))
                categorySection(.income, title: L("Income categories"))
            }
            .scrollContentBackground(.hidden)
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
            }
            .sheet(item: $editingBudget) { b in
                BudgetEditor(existing: b)
            }
            .sheet(isPresented: $addingBudget) {
                BudgetEditor()
            }
            .sheet(item: $editingCategory) { c in
                CategoryEditor(existing: c)
            }
            .sheet(item: $addingCategory) { request in
                CategoryEditor(kind: request.kind, parent: request.parent)
            }
            .alert(L("New travel destination"), isPresented: $addingDestination) {
                TextField(L("Name, e.g. England 2026"), text: $destinationName)
                Button(L("Cancel"), role: .cancel) {}
                Button(L("Add"), action: addDestination)
                    .disabled(destinationName.trimmingCharacters(in: .whitespaces).isEmpty)
            } message: {
                Text(L("Makes a category for the trip, with sub-categories for transport, food, gifts and more."))
            }
            .navigationDestination(item: $openedCategory) { category in
                CategoryGroupView(parent: category, showArchived: showArchived)
            }
        }
    }

    private func addDestination() {
        let name = destinationName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        openedCategory = SeedData.insertTravelDestination(named: name, into: context)
    }

    private func categorySection(_ kind: CategoryKind, title: String) -> some View {
        Section(title) {
            CategoryGrid(categories: categories.filter {
                $0.kind == kind && $0.parent == nil && (showArchived || !$0.isArchived)
            }) { category in
                // Categories with sub-categories open a screen with them; others open the editor.
                if (category.children ?? []).isEmpty {
                    editingCategory = category
                } else {
                    openedCategory = category
                }
            } onAdd: {
                addingCategory = NewCategoryRequest(kind: kind)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: Spacing.xs, leading: 0, bottom: Spacing.xs, trailing: 0))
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
    var onSelect: (MoneyCategory) -> Void
    var onAdd: () -> Void

    var body: some View {
        TileSection(title: nil, items: categories) { category in
            Button {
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
        } trailing: {
            Button(action: onAdd) {
                CircleTile(symbol: "plus", title: L("Add new"), colorHex: Theme.beigeHex)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Add category")
        }
    }
}

/// The sub-categories of one category, e.g. Food › Groceries, Eating out.
struct CategoryGroupView: View {
    let parent: MoneyCategory
    /// Same setting as the Budgets tab's "Show archived".
    var showArchived = false

    @State private var editingCategory: MoneyCategory?
    @State private var addingCategory: NewCategoryRequest?

    private var children: [MoneyCategory] {
        (parent.children ?? [])
            .filter { showArchived || !$0.isArchived }
            .sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
    }

    var body: some View {
        ScrollView {
            CategoryGrid(categories: children) { child in
                editingCategory = child
            } onAdd: {
                addingCategory = NewCategoryRequest(kind: parent.kind, parent: parent)
            }
            .padding(Spacing.screen)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(parent.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { editingCategory = parent }
            }
        }
        .sheet(item: $editingCategory) { c in
            CategoryEditor(existing: c)
        }
        .sheet(item: $addingCategory) { request in
            CategoryEditor(kind: request.kind, parent: request.parent)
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
            ProgressView(value: Double(min(spent, budget.amountMinor)), total: Double(max(budget.amountMinor, 1)))
                .tint(over ? Theme.expenseArc : Theme.incomeArc)
            Text(budget.period == .monthly ? "This month" : "This year")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
