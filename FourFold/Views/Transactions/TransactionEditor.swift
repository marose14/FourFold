import SwiftUI
import SwiftData

/// Add or edit a transaction, with everything on one page. Saved ones open on the summary of `AddTransactionFlow`
/// first, and get here with "Edit expense" in its menu.
struct TransactionEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.name)])
    private var accounts: [Account]
    @SortedCategories() private var categories: [MoneyCategory]

    private let existing: MoneyTransaction?
    private let onSave: () -> Void
    /// Deletes the transaction once this page has closed. Without it, it is deleted here.
    private let onDelete: (() -> Void)?

    @State private var kind: TransactionKind
    @State private var amountText: String
    @State private var date: Date
    @State private var account: Account?
    @State private var toAccount: Account?
    @State private var category: MoneyCategory?
    /// When the amount is divided across categories: one row per category. Empty otherwise.
    @State private var parts: [EditorPart]
    /// The part of an expense you get back.
    @State private var owed: OwedChoice
    @State private var payee: String
    @State private var note: String
    @State private var givePercentText: String
    @State private var confirmDelete = false
    @State private var amountFocused = false
    @State private var receiptChange = ReceiptChange.unchanged
    @State private var receiptScanner = ReceiptScanner()

    /// What Save does with the receipt.
    private enum ReceiptChange {
        case unchanged
        /// Use this receipt instead, or none.
        case changed(ReceiptFile?)
    }

    /// Changes to `existing` that are not saved yet.
    struct Draft {
        var amountText: String
        var date: Date
        var account: Account?
        var toAccount: Account?
        var category: MoneyCategory?
        var parts: [EditorPart]
        var payee: String
        var note: String
        var givePercent: Double
        var receipt: ReceiptFile?
        var changesReceipt: Bool
        var owed: OwedChoice
    }

    init(existing: MoneyTransaction, draft: Draft, onSave: @escaping () -> Void, onDelete: @escaping () -> Void) {
        self.existing = existing
        self.onSave = onSave
        self.onDelete = onDelete
        _kind = State(initialValue: existing.kind)
        _amountText = State(initialValue: draft.amountText)
        _date = State(initialValue: draft.date)
        _account = State(initialValue: draft.account)
        _toAccount = State(initialValue: draft.toAccount)
        _category = State(initialValue: draft.category)
        _parts = State(initialValue: draft.parts)
        _owed = State(initialValue: draft.owed)
        _payee = State(initialValue: draft.payee)
        _note = State(initialValue: draft.note)
        _givePercentText = State(initialValue: Self.percentString(draft.givePercent))
        _receiptChange = State(initialValue: draft.changesReceipt ? .changed(draft.receipt) : .unchanged)
    }

    init(existing: MoneyTransaction? = nil,
         presetKind: TransactionKind = .expense,
         presetCategory: MoneyCategory? = nil,
         presetAccount: Account? = nil) {
        self.existing = existing
        onSave = {}
        onDelete = nil
        let startKind = existing?.kind ?? (presetCategory?.kind == .income ? .income : presetKind)
        _kind = State(initialValue: startKind)
        _amountText = State(initialValue: existing.map { Money.editableString($0.amountMinor) } ?? "")
        _date = State(initialValue: existing?.date ?? Preferences.startDate)
        _account = State(initialValue: existing?.account ?? presetAccount)
        _toAccount = State(initialValue: existing?.kind == .transfer ? existing?.toAccount : nil)
        let back = existing?.kind == .expense ? existing?.movedMinor ?? 0 : 0
        _owed = State(initialValue: back == 0 ? OwedChoice()
                      : OwedChoice(isOn: true, text: Money.editableString(back), account: existing?.toAccount))
        _category = State(initialValue: existing?.category ?? presetCategory)
        _parts = State(initialValue: (existing?.sortedSplits ?? []).map {
            EditorPart(category: $0.category, amountText: Money.editableString($0.amountMinor))
        })
        _payee = State(initialValue: existing?.payee ?? "")
        _note = State(initialValue: existing?.note ?? "")
        _givePercentText = State(initialValue: Self.percentString(existing?.givePercent ?? Preferences.givePercent(for: [presetCategory].compactMap { $0 })))
    }

    private var activeAccounts: [Account] {
        accounts.filter { !$0.isArchived || $0.id == account?.id || $0.id == toAccount?.id || $0.id == owed.account?.id }
    }

    /// The categories to choose from, under the name of the one they are in. Those with sub-categories can't be
    /// chosen themselves, except where an older transaction is already in one.
    private struct CategoryGroup: Identifiable {
        let id: UUID
        /// nil for a category without sub-categories.
        let title: String?
        let categories: [MoneyCategory]
    }

    private var categoryGroups: [CategoryGroup] {
        let wanted: CategoryKind = kind == .income ? .income : .expense
        let inUse = Set(([category] + parts.map(\.category)).compactMap { $0?.id })
        let usable = categories.filter { $0.kind == wanted && (!$0.isArchived || inUse.contains($0.id)) }
        var result: [CategoryGroup] = []
        for top in usable where top.parent == nil {
            let children = usable.filter { $0.parent?.id == top.id }
            let isChoice = !top.hasSubcategories || inUse.contains(top.id)
            result.append(CategoryGroup(id: top.id, title: children.isEmpty ? nil : top.name,
                                        categories: (isChoice ? [top] : []) + children))
        }
        // Children whose parent is archived/missing
        for c in usable where c.parent.map({ parent in !usable.contains { $0.id == parent.id } }) ?? false {
            result.append(CategoryGroup(id: c.id, title: nil, categories: [c]))
        }
        return result
    }

    private var amountMinor: Int? {
        guard let value = Money.parse(amountText), value > 0 || (kind == .expense && value < 0) else { return nil }
        return value
    }

    private var isDividing: Bool { kind != .transfer && parts.count > 1 }

    private var chosenCategories: [MoneyCategory] {
        isDividing ? parts.compactMap(\.category) : [category].compactMap { $0 }
    }

    private var receiptID: UUID? {
        switch receiptChange {
        case .unchanged: return existing?.receipt?.id
        case .changed(let file): return file?.id
        }
    }

    private func loadReceipt() -> ReceiptFile? {
        switch receiptChange {
        case .unchanged: return existing?.receipt?.file
        case .changed(let file): return file
        }
    }

    /// The parts typed so far; nil for a box that is not a number.
    private var partValues: [Int?] { parts.map { SplitAmounts.evaluate($0.amountText) } }

    /// The accounts for money others owe you, in the currency the expense is paid in.
    private var owedAccounts: [Account] {
        let currency = Money.code(for: account?.currencyCode ?? "NOK")
        return activeAccounts.filter {
            ($0.isOwedToMe || $0.id == owed.account?.id) && $0.id != account?.id && Money.code(for: $0.currencyCode) == currency
        }
    }

    private var canGetBack: Bool { kind == .expense && !owedAccounts.isEmpty && (Money.parse(amountText) ?? 0) >= 0 }

    /// What you get back. nil when it is not a number.
    private var owedMinor: Int? { canGetBack ? owed.amountMinor : 0 }

    private var owedIsRight: Bool {
        guard let owedMinor, owedMinor >= 0 else { return false }
        return owedMinor == 0 || owedMinor <= amountMinor ?? 0
    }

    /// A divided amount is valid when every part has an amount and they add up to the total.
    private var partsAddUp: Bool {
        let values = partValues
        // When you get all of it back, nothing is left for the categories.
        guard let amountMinor, let owedMinor,
              owedMinor == amountMinor || values.allSatisfy({ ($0 ?? 0) * amountMinor.signum() > 0 }) else { return false }
        return values.allSatisfy { $0 != nil } && values.reduce(owedMinor) { $0 + ($1 ?? 0) } == amountMinor
    }

    private var isValid: Bool {
        guard amountMinor != nil, let account, owedIsRight else { return false }
        if kind == .transfer {
            guard let toAccount, toAccount.id != account.id else { return false }
        }
        if isDividing && !partsAddUp { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(TransactionKind.allCases) { k in
                            Text(k.title).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                    HStack {
                        Text(Money.symbol(for: account?.currencyCode ?? "NOK"))
                            .font(.system(size: 34, weight: .regular))
                            .foregroundStyle(.secondary)
                        CalculatorField(text: $amountText, font: AppFont.uiFont(size: 44, weight: .semibold),
                                        currencySymbol: Money.symbol(for: account?.currencyCode ?? "NOK"),
                                        isFocused: $amountFocused, shrinksToFit: true)
                    }
                    .padding(.vertical, 6)
                } footer: {
                    if (amountMinor ?? 0) < 0 { MoneyBackNote() }
                }

                Section {
                    DatePicker("Date", selection: $date)

                    Picker(kind == .income ? "To account" : "From account", selection: $account) {
                        Text("Choose…").tag(nil as Account?)
                        AccountPickerRows(accounts: activeAccounts)
                    }

                    if kind == .transfer {
                        Picker("To account", selection: $toAccount) {
                            Text("Choose…").tag(nil as Account?)
                            AccountPickerRows(accounts: activeAccounts)
                        }
                    } else if !isDividing {
                        categoryPicker(L("Category"), selection: $category)
                        Button("Divide across categories…", systemImage: "square.split.2x2") {
                            parts = [EditorPart(category: category, amountText: amountText),
                                     EditorPart(category: nil, amountText: "")]
                        }
                    }
                }

                if isDividing {
                    dividedSection
                }

                if canGetBack {
                    owedSection
                }

                if kind == .income {
                    Section {
                        HStack {
                            Text("Give away")
                            Spacer()
                            TextField("0", text: $givePercentText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 80)
                            Text("%")
                        }
                    } footer: {
                        if let amountMinor {
                            Text("\(Money.format(Giving.share(of: amountMinor, percent: givePercent))) goes to the giving bucket. The whole amount stays in the account.")
                        }
                    }
                }

                Section {
                    TextField(kind == .income ? "From (e.g. employer)" : "Payee (e.g. Rema 1000)", text: $payee)
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }

                if kind == .expense || receiptID != nil {
                    receiptSection
                }

                if existing != nil {
                    Section {
                        Button("Delete transaction", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "New \(kind.title.lowercased())" : "Edit \(kind.title.lowercased())")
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
            .onChange(of: chosenCategories.map(\.id)) {
                // A new income starts with its category's share; a saved one keeps its own.
                guard existing == nil, kind == .income else { return }
                givePercentText = Self.percentString(Preferences.givePercent(for: chosenCategories))
            }
            .onChange(of: kind) { _, newKind in
                if newKind == .transfer {
                    category = nil
                    parts = []
                } else if let c = category, c.kind != (newKind == .income ? .income : .expense) {
                    category = nil
                }
                let wanted: CategoryKind = newKind == .income ? .income : .expense
                for index in parts.indices where parts[index].category?.kind != wanted {
                    parts[index].category = nil
                }
            }
            .onAppear {
                if account == nil {
                    account = activeAccounts.first { $0.type == .checking && !$0.isArchived } ?? activeAccounts.first
                }
                if existing == nil { amountFocused = true }
            }
            .confirmationDialog(L("Delete this transaction?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("Delete"), role: .destructive) {
                    if let onDelete {
                        onDelete()
                    } else {
                        if let existing { context.remove(existing) }
                        context.saveOrWarn()
                    }
                    dismiss()
                }
                Button(L("Cancel"), role: .cancel) {}
            }
            .receiptReading(receiptScanner)
        }
    }

    private var receiptSection: some View {
        Section {
            if let receiptID {
                ReceiptCard(id: receiptID, load: loadReceipt) { receiptChange = .changed(nil) }
            } else {
                ReceiptPicker { source in
                    let hasBlanks = payee.isEmpty || amountText.isEmpty || (category == nil && !isDividing)
                    receiptScanner.read(source, fillsIn: hasBlanks, items: .ignore, categories: categories, in: context,
                                        onAttach: { receiptChange = .changed($0) },
                                        onRead: { info, suggested, _ in fillIn(from: info, suggested: suggested) })
                } label: {
                    Label("Add receipt", systemImage: "doc.text.viewfinder")
                }
            }
        }
    }

    /// Only fills in what is still empty; nothing you typed is changed.
    private func fillIn(from info: ReceiptInfo, suggested: MoneyCategory?) {
        if payee.isEmpty, let merchant = info.merchant { payee = merchant }
        if category == nil, !isDividing, kind == .expense { category = suggested }
        let currency = account?.currencyCode ?? "NOK"
        if amountText.isEmpty, let total = info.totalMinor, (info.foreignCurrency ?? currency) == currency {
            amountText = Money.editableString(total)
        }
    }

    /// One row per category: which category and its part ("25 + 12" works too).
    private var dividedSection: some View {
        Section {
            ForEach($parts) { $part in
                HStack {
                    categoryPicker(L("Category"), selection: $part.category, fullNames: true)
                        .labelsHidden()
                    Spacer(minLength: 8)
                    CalculatorField(text: $part.amountText, alignment: .right,
                                    currencySymbol: Money.symbol(for: account?.currencyCode ?? "NOK"), shrinksToFit: true)
                        .frame(maxWidth: 130)
                }
            }
            .onDelete { offsets in
                parts.remove(atOffsets: offsets)
                if parts.count == 1 {
                    // Back to one category.
                    category = parts[0].category
                    parts = []
                }
            }
            Button("Add category", systemImage: "plus") {
                parts.append(EditorPart(category: nil, amountText: ""))
            }
        } header: {
            Text("Divided across categories")
        } footer: {
            Text(dividedStatus)
        }
    }

    /// How much of the expense you get back, and what that leaves for you.
    private var owedSection: some View {
        Section {
            Toggle("I get some of this back", isOn: $owed.isOn.animation())
            if owed.isOn {
                HStack {
                    if owedAccounts.count > 1 {
                        Picker("Account", selection: Binding(get: { owed.account(among: owedAccounts) }, set: { owed.account = $0 })) {
                            ForEach(owedAccounts) { Text($0.name).tag($0 as Account?) }
                        }
                        .labelsHidden()
                    } else {
                        Text(owedAccounts.first?.name ?? "")
                    }
                    Spacer(minLength: 8)
                    CalculatorField(text: $owed.text, alignment: .right,
                                    currencySymbol: Money.symbol(for: account?.currencyCode ?? "NOK"), shrinksToFit: true)
                        .frame(maxWidth: 130)
                }
            }
        } footer: {
            if owed.isOn, let amountMinor {
                if !owedIsRight {
                    Text(owedMinor.map { $0 >= 0 } == true ? L("That is more than the price") : L("Not a number"))
                } else if let owedMinor, owedMinor > 0 {
                    Text(L("Your share: \(Money.format(amountMinor - owedMinor, currency: account?.currencyCode ?? "NOK", decimals: true))"))
                }
            }
        }
    }

    /// "Adds up ✓", or how much is left / too much compared with the amount at the top.
    private var dividedStatus: String {
        let values = partValues
        if values.contains(where: { $0 == nil }) { return L("One of the amounts is not a number.") }
        let sum = values.reduce(owedMinor ?? 0) { $0 + ($1 ?? 0) }
        let total = amountMinor ?? 0
        let currency = account?.currencyCode ?? "NOK"
        let sign = total < 0 ? -1 : 1   // money back is divided in negative parts
        if sum * sign > total * sign { return L("\(Money.format(abs(sum - total), currency: currency, decimals: true)) more than the amount.") }
        if sum * sign < total * sign { return L("\(Money.format(abs(total - sum), currency: currency, decimals: true)) left to place.") }
        if owedMinor != total, values.contains(where: { ($0 ?? 0) * sign <= 0 }) { return L("Every category needs an amount, or swipe it away.") }
        return L("Adds up to \(Money.format(total, currency: currency, decimals: true)) ✓")
    }

    /// - Parameter fullNames: "Food › Groceries" instead of "Groceries" (for the short rows of a divided amount).
    private func categoryPicker(_ title: String, selection: Binding<MoneyCategory?>, fullNames: Bool = false) -> some View {
        Picker(title, selection: selection) {
            Text("Uncategorized").tag(nil as MoneyCategory?)
            ForEach(categoryGroups) { group in
                if let title = group.title {
                    Section(title) { categoryRows(group.categories, fullNames: fullNames) }
                } else {
                    categoryRows(group.categories, fullNames: fullNames)
                }
            }
        }
    }

    private func categoryRows(_ categories: [MoneyCategory], fullNames: Bool) -> some View {
        ForEach(categories) { c in
            Text(fullNames ? c.fullName : c.name).tag(c as MoneyCategory?)
        }
    }

    /// The give-away percent typed in, limited to 0…100.
    private var givePercent: Double {
        let value = Double(givePercentText.replacingOccurrences(of: ",", with: ".")) ?? 0
        return min(max(value, 0), 100)
    }

    static func percentString(_ value: Double) -> String {
        value.text(.number.precision(.fractionLength(0...1)))
    }

    private func save() {
        guard isValid, let amountMinor else { return }
        let t: MoneyTransaction
        if let existing {
            t = existing
        } else {
            t = MoneyTransaction()
            context.insert(t)
            Preferences.rememberDate(date)
        }
        t.kind = kind
        t.amountMinor = amountMinor
        t.date = date
        t.account = account
        if kind == .transfer {
            t.toAccount = toAccount
            t.owedMinor = 0
        } else {
            t.setOwed(owedMinor ?? 0, in: owed.account(among: owedAccounts))
        }
        if isDividing {
            t.setCategoryParts(parts.map { (category: $0.category, amountMinor: SplitAmounts.evaluate($0.amountText) ?? 0) },
                               in: context)
        } else {
            if t.isSplit { t.setCategoryParts([], in: context) }
            t.category = kind == .transfer ? nil : category
        }
        t.payee = payee.trimmingCharacters(in: .whitespacesAndNewlines)
        t.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        t.givePercent = kind == .income ? givePercent : 0
        if case .changed(let file) = receiptChange { t.setReceipt(file, in: context) }
        t.updatedAt = .now
        context.saveOrWarn()
        onSave()
        dismiss()
    }
}

/// Shown under a negative price, so a minus typed by mistake is noticed.
struct MoneyBackNote: View {
    var body: some View {
        Text("Money back: goes into the account and lowers what you have spent in the category.")
            .font(.footnote)
            .foregroundStyle(Theme.ink.opacity(0.6))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One category row of a divided transaction in the editor.
struct EditorPart: Identifiable {
    let id = UUID()
    var category: MoneyCategory?
    var amountText: String
}

#Preview {
    TransactionEditor()
        .modelContainer(Persistence.preview)
}
