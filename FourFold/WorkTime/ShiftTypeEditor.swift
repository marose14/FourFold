import SwiftUI
import SwiftData

/// Making or changing a shift type: a ready-made shift with its own name, colour, icon, pay and closing addition.
struct ShiftTypeEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    private let existing: ShiftType?
    private let usual: PayRates

    @State private var name: String
    @State private var hourlyText: String
    @State private var hasClosing: Bool
    @State private var colorHex: String
    /// nil until an icon is chosen: the icon then follows the closing addition.
    @State private var symbol: String?

    init(existing: ShiftType? = nil, usual: PayRates) {
        self.existing = existing
        self.usual = usual
        _name = State(initialValue: existing?.name ?? "")
        _hourlyText = State(initialValue: existing?.hourlyMinor.map { Money.editableString($0) } ?? "")
        _hasClosing = State(initialValue: existing?.hasClosing ?? false)
        _colorHex = State(initialValue: existing?.colorHex ?? Theme.palette[1])
        _symbol = State(initialValue: existing?.symbol)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var isValid: Bool { !trimmedName.isEmpty && (hourlyText.isEmpty || (Money.parse(hourlyText) ?? 0) > 0) }

    private var shownSymbol: Binding<String> {
        Binding(get: { symbol ?? WorkTime.symbol(for: nil, hasClosing: hasClosing) }, set: { symbol = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        SymbolBadge(symbol: shownSymbol.wrappedValue, colorHex: colorHex, size: 40)
                        TextField("Name, e.g. Evening or Saturday", text: $name)
                    }
                }

                Section {
                    PayRow(title: L("Hourly pay"), text: $hourlyText, placeholder: Money.editableString(usual.hourlyMinor))
                    if usual.closingMinor > 0 {
                        Toggle("Closing addition", isOn: $hasClosing)
                            .tint(Theme.slate)
                    }
                } footer: {
                    Text("Leave the hourly pay empty to use your usual pay, \(WorkTime.money(usual.hourlyMinor)). You can still switch the closing addition on or off for each shift.")
                }

                Section("Colour") {
                    ColorSwatchPicker(selection: $colorHex)
                }

                Section("Icon") {
                    SymbolPicker(symbols: WorkTime.symbols, selection: shownSymbol, colorHex: colorHex)
                }
            }
            .navigationTitle(existing == nil ? "New shift type" : "Change shift type")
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
        }
    }

    private func save() {
        let type = existing ?? ShiftType(name: "", colorHex: colorHex)
        if existing == nil {
            // After the others.
            let others = (try? context.fetch(FetchDescriptor<ShiftType>())) ?? []
            type.sortOrder = (others.map(\.sortOrder).max() ?? -1) + 1
            context.insert(type)
        }
        type.name = trimmedName
        type.colorHex = colorHex
        type.symbol = symbol
        type.hourlyMinor = Money.parse(hourlyText)
        type.hasClosing = hasClosing
        context.saveOrWarn()
        dismiss()
    }
}
