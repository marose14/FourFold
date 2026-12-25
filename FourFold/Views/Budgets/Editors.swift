import SwiftUI
import SwiftData

// MARK: - Category editor

struct CategoryEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]

    private let existing: MoneyCategory?
    private let existingID: UUID?
    private let hasChildren: Bool

    @State private var name: String
    @State private var kind: CategoryKind
    @State private var parent: MoneyCategory?
    @State private var symbol: String
    @State private var colorHex: String
    @State private var isArchived: Bool
    @State private var isGiving: Bool
    @State private var isGift: Bool
    /// Incomes: new ones start with the usual share to give.
    @State private var givesFromIncome: Bool
    @State private var confirmDelete = false

    /// - Parameter parent: for a new category, puts it inside this one.
    init(existing: MoneyCategory? = nil, kind: CategoryKind = .expense, parent: MoneyCategory? = nil) {
        self.existing = existing
        self.existingID = existing?.id
        self.hasChildren = !(existing?.children ?? []).isEmpty
        _name = State(initialValue: existing?.name ?? "")
        _kind = State(initialValue: existing?.kind ?? parent?.kind ?? kind)
        _parent = State(initialValue: existing?.parent ?? parent)
        _symbol = State(initialValue: existing?.symbol ?? parent?.symbol ?? "tag.fill")
        _colorHex = State(initialValue: existing?.colorHex ?? parent?.colorHex ?? Theme.palette[0])
        _isArchived = State(initialValue: existing?.isArchived ?? false)
        _isGiving = State(initialValue: existing?.isGiving ?? false)
        _isGift = State(initialValue: existing.map(Preferences.isMarkedAsGift) ?? false)
        _givesFromIncome = State(initialValue: !(existing.map(Preferences.isMarkedAsNonGiving) ?? false))
    }

    /// Only top-level categories of the same kind can be parents (two levels max).
    private var parentOptions: [MoneyCategory] {
        categories.filter { $0.parent == nil && $0.kind == kind && $0.id != existingID }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        SymbolBadge(symbol: symbol, colorHex: colorHex, size: 40)
                        TextField("Name", text: $name)
                            .font(.title3)
                    }
                    Picker("Type", selection: $kind) {
                        ForEach(CategoryKind.allCases) { k in
                            Text(k.title).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)
                    if !hasChildren {
                        Picker("Inside", selection: $parent) {
                            Text("Nothing (top level)").tag(nil as MoneyCategory?)
                            ForEach(parentOptions) { p in
                                Text(p.name).tag(p as MoneyCategory?)
                            }
                        }
                    }
                }

                Section("Colour") {
                    ColorSwatchPicker(selection: $colorHex)
                }

                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(Theme.categorySymbols, id: \.self) { s in
                            Image(symbol: s)
                                .font(.system(size: 18))
                                .frame(width: 40, height: 40)
                                .background(s == symbol ? Color(hex: colorHex).opacity(0.35) : Color.clear)
                                .clipShape(Circle())
                                .onTapGesture { symbol = s }
                                .accessibilityLabel(s)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if kind == .expense && parent == nil {
                    Section {
                        Toggle("Giving category", isOn: $isGiving)
                    } footer: {
                        Text("Expenses here (and in its sub-categories) are counted as given from the giving bucket.")
                    }
                }

                if kind == .expense && !isGiving && !(parent.map(Preferences.isGift) ?? false) {
                    Section {
                        Toggle("Gift category", isOn: $isGift)
                    } footer: {
                        Text("Items from a receipt that you put here (or in its sub-categories) are not remembered for next time. The same goes for giving categories.")
                    }
                }

                if kind == .income && (parent.map(Preferences.givesFromIncome) ?? true) {
                    Section {
                        Toggle("Give away a share", isOn: $givesFromIncome)
                    } footer: {
                        Text("New incomes here (and in its sub-categories) start with the share set in the menu. When this is off, they start at 0%. You can still change it for each income.")
                    }
                }

                Section {
                    Toggle("Archived", isOn: $isArchived)
                } footer: {
                    Text("Archived categories keep their history but are hidden when adding transactions, and on the Budgets tab unless Show archived is on in the ☰ menu.")
                }

                if existing != nil {
                    Section {
                        Button("Delete category", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(existing == nil ? "New category" : "Edit category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onChange(of: kind) { _, newKind in
                if let p = parent, p.kind != newKind { parent = nil }
            }
            .confirmationDialog(L("Delete category?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("Delete"), role: .destructive) {
                    let target = existing
                    dismiss()
                    if let target { context.remove(target) }
                    try? context.save()
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("Transactions in this category become uncategorized. Sub-categories and budgets for it are deleted."))
            }
        }
    }

    private func save() {
        let category: MoneyCategory
        if let existing {
            category = existing
        } else {
            category = MoneyCategory(name: "", kind: kind,
                                     sortOrder: (categories.map(\.sortOrder).max() ?? -1) + 1)
            context.insert(category)
        }
        category.name = name.trimmingCharacters(in: .whitespaces)
        category.kind = kind
        category.parent = hasChildren ? nil : parent
        category.symbol = symbol
        category.colorHex = colorHex
        category.isArchived = isArchived
        category.isGiving = kind == .expense && category.parent == nil && isGiving
        Preferences.markAsGift(category, kind == .expense && isGift)
        Preferences.markAsNonGiving(category, kind == .income && !givesFromIncome)
        try? context.save()
        dismiss()
    }
}

// MARK: - Budget editor

struct BudgetEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]
    @Query private var budgets: [Budget]

    private let existing: Budget?

    @State private var name: String
    @State private var amountText: String
    @State private var period: BudgetPeriod
    @State private var category: MoneyCategory?
    @State private var isArchived: Bool
    @State private var confirmDelete = false

    init(existing: Budget? = nil) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _amountText = State(initialValue: existing.map { Money.editableString($0.amountMinor) } ?? "")
        _period = State(initialValue: existing?.period ?? .monthly)
        _category = State(initialValue: existing?.category)
        _isArchived = State(initialValue: existing?.isArchived ?? false)
    }

    private var expenseCategories: [MoneyCategory] {
        var result: [MoneyCategory] = []
        let usable = categories.filter { $0.kind == .expense && !$0.isArchived }
        for top in usable where top.parent == nil {
            result.append(top)
            result.append(contentsOf: usable.filter { $0.parent?.id == top.id })
        }
        return result
    }

    private var isValid: Bool {
        category != nil && (Money.parse(amountText) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Category", selection: $category) {
                        Text("Choose…").tag(nil as MoneyCategory?)
                        ForEach(expenseCategories) { c in
                            Text(c.parent == nil ? c.name : "    \(c.name)").tag(c as MoneyCategory?)
                        }
                    }
                    TextField("Name (defaults to category)", text: $name)
                    CalculatorField(placeholder: L("Amount"), text: $amountText)
                    Picker("Period", selection: $period) {
                        ForEach(BudgetPeriod.allCases) { p in
                            Text(p.title).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("A budget on a top-level category also counts its sub-categories.")
                }

                if existing != nil {
                    Section {
                        Toggle("Archived", isOn: $isArchived)
                    } footer: {
                        Text("Archived budgets are hidden on the Budgets tab. Turn on Show archived in the ☰ menu to see them.")
                    }
                    Section {
                        Button("Delete budget", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(existing == nil ? "New budget" : "Edit budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!isValid)
                }
            }
            .confirmationDialog(L("Delete budget?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("Delete"), role: .destructive) {
                    let target = existing
                    dismiss()
                    if let target { context.delete(target) }
                    try? context.save()
                }
                Button(L("Cancel"), role: .cancel) {}
            }
        }
    }

    private func save() {
        guard let amount = Money.parse(amountText), amount > 0, let category else { return }
        let budget: Budget
        if let existing {
            budget = existing
        } else {
            budget = Budget(name: "", amountMinor: amount)
            context.insert(budget)
        }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        budget.name = trimmed.isEmpty ? category.name : trimmed
        budget.amountMinor = amount
        budget.period = period
        budget.category = category
        budget.isArchived = isArchived
        try? context.save()
        dismiss()
    }
}
