import SwiftUI

/// What the item editor is for.
enum ReceiptItemTask: Identifiable {
    case add
    case change(PlacedItem)
    case split(PlacedItem)

    var id: String {
        switch self {
        case .add: return "add"
        case .change(let item): return "change \(item.id)"
        case .split(let item): return "split \(item.id)"
        }
    }
}

/// Adds an item that was missed on the receipt, corrects one, or splits one in two.
struct ReceiptItemEditor: View {
    let task: ReceiptItemTask
    /// The categories to choose from.
    let options: [MoneyCategory]
    /// Where items you get back go. nil when that can't be chosen.
    let owedAccount: Account?
    let currency: String
    /// The item, or both parts of a split one.
    var onSave: ([PlacedItem]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var amountText: String
    @State private var amountFocused = false
    /// The category, or `owedAccount`.
    @State private var placeID: UUID?
    @State private var isDiscount: Bool
    /// The second part of a split item. It gets what the first one leaves.
    @State private var restName: String
    @State private var restPlaceID: UUID?

    init(task: ReceiptItemTask, options: [MoneyCategory], owedAccount: Account?, currency: String,
         onSave: @escaping ([PlacedItem]) -> Void) {
        self.task = task
        self.options = options
        self.owedAccount = owedAccount
        self.currency = currency
        self.onSave = onSave
        var item: PlacedItem?
        var amount = 0
        switch task {
        case .add: break
        case .change(let changing):
            item = changing
            amount = abs(changing.amountMinor)
        case .split(let splitting):
            item = splitting
            amount = splitting.amountMinor / 2
        }
        let place = item?.isOwed == true ? owedAccount?.id : item?.category?.id
        _name = State(initialValue: item?.name ?? "")
        _amountText = State(initialValue: amount == 0 ? "" : Money.editableString(amount))
        _placeID = State(initialValue: place)
        _isDiscount = State(initialValue: (item?.amountMinor ?? 0) < 0)
        _restName = State(initialValue: item?.name ?? "")
        _restPlaceID = State(initialValue: place)
    }

    /// The item being split.
    private var whole: PlacedItem? {
        if case .split(let item) = task { return item }
        return nil
    }

    private var title: String {
        switch task {
        case .add: return L("Add item")
        case .change: return L("Change item")
        case .split: return L("Split item")
        }
    }

    private var amount: Int? {
        guard let amount = Money.parse(amountText), amount > 0 else { return nil }
        if let whole, amount >= whole.amountMinor { return nil }
        return amount
    }

    private var canSave: Bool {
        !trimmed(name).isEmpty && amount != nil && (whole == nil || !trimmed(restName).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    AmountRow(title: L("Price"), text: $amountText, currency: currency, isFocused: $amountFocused)
                    categoryPicker($placeID)
                    if whole == nil {
                        Toggle("Discount", isOn: $isDiscount)
                            .tint(Theme.slate)
                    }
                } header: {
                    if whole != nil { Text("First part") }
                } footer: {
                    if isDiscount { Text("The price is taken off the total.") }
                }
                if let whole {
                    Section {
                        TextField("Name", text: $restName)
                        LabeledContent("Price", value: amount.map { money(whole.amountMinor - $0) } ?? "–")
                            .monospacedDigit()
                        categoryPicker($restPlaceID)
                    } header: {
                        Text("Second part")
                    } footer: {
                        Text(amount == nil ? "The first part must be less than \(money(whole.amountMinor))."
                                           : "Together \(money(whole.amountMinor)). How you split an item is not remembered for next time.")
                    }
                }
            }
            .font(AppFont.body)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }

    private func categoryPicker(_ selection: Binding<UUID?>) -> some View {
        Picker("Category", selection: selection) {
            Text("Not sorted").tag(nil as UUID?)
            if let owedAccount {
                Label { Text(owedAccount.name) } icon: { Image(symbol: owedAccount.symbol) }.tag(Optional(owedAccount.id))
            }
            ForEach(options) { category in
                Label { Text(category.fullName) } icon: { Image(symbol: category.symbol) }.tag(Optional(category.id))
            }
        }
        .tint(Theme.slate)
    }

    private func save() {
        guard let amount else { return }
        let isOwed = isOwed(placeID)
        let category = options.first { $0.id == placeID }
        switch task {
        case .add:
            onSave([PlacedItem(name: trimmed(name), amountMinor: isDiscount ? -amount : amount,
                               category: category, isMoved: category != nil, isOwed: isOwed)])
        case .change(var item):
            item.rename(trimmed(name))
            item.amountMinor = isDiscount ? -amount : amount
            item.isOwed = isOwed
            // One you get back remembers the category it was in.
            if !isOwed {
                if item.category?.id != category?.id { item.isMoved = category != nil }
                item.category = category
            }
            onSave([item])
        case .split(let item):
            var parts = item.split(first: amount, named: trimmed(name), in: isOwed ? item.category : category,
                                   restNamed: trimmed(restName),
                                   in: self.isOwed(restPlaceID) ? item.category : options.first { $0.id == restPlaceID })
            parts[0].isOwed = isOwed
            parts[1].isOwed = self.isOwed(restPlaceID)
            onSave(parts)
        }
    }

    private func isOwed(_ place: UUID?) -> Bool { place != nil && place == owedAccount?.id }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func money(_ amount: Int) -> String { Money.format(amount, currency: currency, decimals: true) }
}

/// "Total   300 kr", with the calculator for typing the amount.
struct AmountRow: View {
    let title: String
    @Binding var text: String
    let currency: String
    @Binding var isFocused: Bool
    var font = AppFont.uiFont(size: 17)
    var placeholder = "0"
    /// Shown instead of the currency, for a number that isn't money, e.g. "hours".
    var unit: String? = nil

    var body: some View {
        let unit = unit ?? Money.symbol(for: currency)
        HStack(spacing: Spacing.s) {
            Text(title)
            CalculatorField(placeholder: placeholder, text: $text, font: font, alignment: .right, currencySymbol: unit,
                            isFocused: $isFocused, shrinksToFit: true)
                .accessibilityLabel(title)
            Text(unit)
                .foregroundStyle(Theme.ink.opacity(0.6))
        }
        .font(AppFont.body)
        .foregroundStyle(Theme.ink)
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }
}
