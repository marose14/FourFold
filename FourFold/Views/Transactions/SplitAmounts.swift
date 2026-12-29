import SwiftUI

// Dividing one purchase across several categories, e.g. a grocery receipt with food,
// soap and snacks. It is still one transaction on the account (the receipt total);
// each category gets its own part (see `MoneyTransaction.splits`).

/// The amounts typed on the price page for a divided purchase, and whether they add up.
struct SplitAmounts {
    var categories: [MoneyCategory]
    /// The receipt total, as typed. May be left empty: then the parts make the total.
    var totalText: String
    /// Each category's box, as typed. A box can hold a sum, e.g. "25 + 12,50 + 8".
    var partTexts: [UUID: String]
    /// An expense may be money back: a negative total, divided in negative parts.
    var allowsNegative = false
    /// The part you get back: the name of its account and its box, as typed. It counts in the total too.
    var owed: (name: String, text: String)? = nil

    /// "25 + 12,50" → 3750 (minor units); any calculator sum works. Empty → 0. nil when not a number.
    static func evaluate(_ text: String) -> Int? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return 0 }
        return Money.parse(text)
    }

    func text(for category: MoneyCategory) -> String { partTexts[category.id] ?? "" }

    /// The category's part, or nil when its box is not a number.
    func value(of category: MoneyCategory) -> Int? { Self.evaluate(text(for: category)) }

    /// The parts typed so far (boxes that are not a number count as 0).
    var partsTotal: Int { categories.reduce(owedMinor ?? 0) { $0 + (value(of: $1) ?? 0) } }

    /// What you get back; nil when its box is not a number.
    var owedMinor: Int? { owed.map { Self.evaluate($0.text) } ?? 0 }

    var typedTotal: Int? {
        guard let value = Money.parse(totalText), value > 0 || (allowsNegative && value < 0) else { return nil }
        return value
    }

    /// The transaction's amount: the typed total, or else the parts added up.
    var total: Int { typedTotal ?? partsTotal }

    /// How much of the typed total is not in a category yet (negative when the parts are too much).
    var remaining: Int { total - partsTotal }

    /// -1 when dividing money back, so the checks below work the same way for both.
    var sign: Int { allowsNegative && total < 0 ? -1 : 1 }

    enum Status: Equatable {
        /// Nothing typed yet.
        case empty
        /// A box holds something that is not a number.
        case notANumber(String)
        /// The parts are more than the total.
        case tooMuch(Int)
        /// Part of the total is not in a category yet.
        case left(Int)
        /// A category still has no amount.
        case missing(String)
        /// Everything adds up to this total.
        case done(Int)
    }

    var status: Status {
        if let bad = categories.first(where: { value(of: $0) == nil }) { return .notANumber(bad.name) }
        if let owed, (owedMinor ?? -1) < 0 { return .notANumber(owed.name) }
        if partsTotal == 0 && typedTotal == nil { return .empty }
        if remaining * sign < 0 { return .tooMuch(abs(remaining)) }
        if remaining * sign > 0 { return .left(abs(remaining)) }
        // When you get all of it back, nothing is left for the categories.
        if owedMinor != total, let empty = categories.first(where: { (value(of: $0) ?? 0) * sign <= 0 }) { return .missing(empty.name) }
        return .done(total)
    }

    var isReady: Bool {
        if case .done = status { return true }
        return false
    }

    /// The parts to save, in the order the categories were chosen.
    var parts: [(category: MoneyCategory?, amountMinor: Int)] {
        categories.map { (category: $0, amountMinor: value(of: $0) ?? 0) }
    }
}

/// The price page for a divided purchase: the receipt total, a coloured bar showing how much
/// of it is placed, and a box per category. Each box adds up as you go ("25 + 12"),
/// so you can read straight down the receipt.
struct SplitAmountsEditor: View {
    @Binding var totalText: String
    @Binding var partTexts: [UUID: String]
    let categories: [MoneyCategory]
    let currency: String
    var allowsNegative = false
    /// The part you get back. nil when that can't be chosen.
    var owed: Binding<OwedChoice>? = nil
    /// The accounts it can be put in.
    var owedAccounts: [Account] = []
    /// The page with the boxes is in place, so the calculator can be open.
    var isOpen = true

    private enum Field: Hashable {
        case total
        case part(UUID)
        case owed
    }

    @State private var focus: Field?

    private var split: SplitAmounts {
        SplitAmounts(categories: categories, totalText: totalText, partTexts: partTexts, allowsNegative: allowsNegative,
                     owed: owedChoice.map { ($0.account(among: owedAccounts)?.name ?? "", $0.text) })
    }

    private var owedChoice: OwedChoice? { owed.flatMap { $0.wrappedValue.isOn ? $0.wrappedValue : nil } }

    /// Each part's colour and amount, for the bar.
    private func barParts(_ split: SplitAmounts) -> [(String, Int)] {
        var parts = categories.map { ($0.colorHex, (split.value(of: $0) ?? 0) * split.sign) }
        if let choice = owedChoice {
            parts.append((choice.account(among: owedAccounts)?.colorHex ?? Theme.beigeHex, split.owedMinor ?? 0))
        }
        return parts
    }

    private var symbol: String { Money.symbol(for: currency) }

    var body: some View {
        let split = split
        VStack(spacing: Spacing.s) {
            totalRow(split)
                .padding(.horizontal, Spacing.screen)
            VStack(spacing: Spacing.xs) {
                SplitBar(parts: barParts(split), total: split.total * split.sign)
                statusText(split.status)
            }
            .padding(.horizontal, Spacing.screen)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: Spacing.xs) {
                        ForEach(categories) { category in
                            partRow(category, split: split)
                                .id(category.id)
                        }
                        if let owed {
                            if owed.wrappedValue.isOn {
                                OwedRow(owed: owed, accounts: owedAccounts, currency: currency, isFocused: focusBinding(.owed))
                                    .id(Field.owed)
                            } else {
                                OwedPill {
                                    withAnimation(.easeOut(duration: 0.2)) { owed.wrappedValue.isOn = true }
                                    focus = .owed
                                }
                                .padding(.top, Spacing.xs)
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.m)
                    .padding(.vertical, Spacing.xxs)
                }
                .scrollDismissesKeyboard(.never)
                .onChange(of: focus) { _, field in
                    if case .part(let id) = field {
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    } else if field == .owed {
                        withAnimation { proxy.scrollTo(Field.owed, anchor: .center) }
                    }
                }
            }

            if case .part(let id) = focus, let category = categories.first(where: { $0.id == id }) {
                boxActions(for: category.name, text: binding(for: category), split: split)
                    .transition(.opacity)
            } else if focus == .owed, let owed, let choice = owedChoice {
                boxActions(for: choice.account(among: owedAccounts)?.name ?? "", text: owed.text, split: split)
                    .transition(.opacity)
            }
        }
        .padding(.top, Spacing.xs)
        .animation(.easeOut(duration: 0.2), value: focus)
        .onChange(of: isOpen, initial: true) {
            guard isOpen else {
                focus = nil
                return
            }
            // Start where there is something to type: the total, else the first empty box.
            if split.typedTotal == nil {
                focus = .total
            } else if let empty = categories.first(where: { split.text(for: $0).isEmpty }) {
                focus = .part(empty.id)
            }
        }
    }

    // MARK: Total

    private func totalRow(_ split: SplitAmounts) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: Spacing.xs) {
            Text("TOTAL")
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .foregroundStyle(Theme.ink.opacity(0.6))
            Spacer(minLength: Spacing.s)
            VStack(spacing: Spacing.xxs) {
                // With no total typed, the parts added up show as a hint.
                CalculatorField(placeholder: split.partsTotal * split.sign > 0 ? Money.editableString(split.partsTotal) : "0",
                                text: $totalText, font: AppFont.uiFont(size: 28, weight: .semibold),
                                alignment: .right, currencySymbol: symbol,
                                isFocused: focusBinding(.total), shrinksToFit: true)
                Rectangle()
                    .fill(Theme.ink.opacity(focus == .total ? 0.8 : 0.3))
                    .frame(height: 1)
            }
            .frame(maxWidth: 200)
            Text(symbol)
                .font(AppFont.title)
                .foregroundStyle(Theme.ink)
        }
        .contentShape(Rectangle())
        .onTapGesture { focus = .total }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Receipt total in \(symbol)")
    }

    @ViewBuilder
    private func statusText(_ status: SplitAmounts.Status) -> some View {
        let (text, color): (String, Color) = {
            switch status {
            case .empty:
                return (L("Type the total, then each category's part"), Theme.ink.opacity(0.55))
            case .notANumber(let name):
                return (L("Check the amount for \(name)"), Theme.warningText)
            case .tooMuch(let amount):
                return (L("\(Money.format(amount, currency: currency, decimals: true)) too much"), Theme.warningText)
            case .left(let amount):
                return (L("\(Money.format(amount, currency: currency, decimals: true)) left to place"), Theme.ink.opacity(0.7))
            case .missing(let name):
                return (L("Add an amount for \(name)"), Theme.ink.opacity(0.7))
            case .done(let total):
                return (L("Adds up to \(Money.format(total, currency: currency, decimals: true)) ✓"), Theme.okText)
            }
        }()
        Text(text)
            .font(AppFont.caption)
            .monospacedDigit()
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentTransition(.numericText())
            .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: Category boxes

    private func partRow(_ category: MoneyCategory, split: SplitAmounts) -> some View {
        let isFocused = focus == .part(category.id)
        let text = split.text(for: category)
        let value = split.value(of: category)
        let shape = RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous)

        return HStack(spacing: Spacing.s) {
            SymbolBadge(symbol: category.symbol, colorHex: category.colorHex, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(category.name)
                    .font(AppFont.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let parent = category.parent {
                    Text(parent.name)
                        .font(AppFont.tileSubtitle)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: Spacing.xs)
            VStack(alignment: .trailing, spacing: 1) {
                CalculatorField(text: binding(for: category), font: AppFont.uiFont(size: 20),
                                alignment: .right, currencySymbol: symbol,
                                isFocused: focusBinding(.part(category.id)), shrinksToFit: true)
                // A box holding a sum shows what it comes to.
                if Calculator.isExpression(text) {
                    Text(value.map { "= \(Money.format($0, currency: currency, decimals: true))" } ?? "Not a number")
                        .font(AppFont.tileSubtitle)
                        .monospacedDigit()
                        .foregroundStyle(value == nil ? Theme.warningText : Theme.ink.opacity(0.55))
                }
            }
            .frame(minWidth: 70, maxWidth: 150)
            Text(symbol)
                .font(AppFont.body)
                .foregroundStyle(Theme.ink.opacity(0.6))
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, 6)
        .frame(minHeight: 52)
        .background(.white, in: shape)
        .overlay {
            shape.strokeBorder(isFocused ? Theme.ink : .clear, lineWidth: 1.5)
        }
        .contentShape(shape)
        .onTapGesture { focus = .part(category.id) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(category.name), \(Money.format(value ?? 0, currency: currency, decimals: true))")
    }

    /// Open / closed state of one box's calculator, kept in `focus`.
    private func focusBinding(_ field: Field) -> Binding<Bool> {
        Binding(get: { focus == field },
                set: { isOn in
                    if isOn { focus = field } else if focus == field { focus = nil }
                })
    }

    private func binding(for category: MoneyCategory) -> Binding<String> {
        Binding(get: { partTexts[category.id] ?? "" },
                set: { partTexts[category.id] = $0 })
    }

    /// Under the boxes while one is being typed in: add another item to it, or put the rest of the total in it.
    private func boxActions(for name: String, text: Binding<String>, split: SplitAmounts) -> some View {
        let current = text.wrappedValue.trimmingCharacters(in: .whitespaces)
        let canAdd = !current.isEmpty && !current.hasSuffix("+")
        let rest = split.typedTotal != nil ? split.remaining : 0
        let hasRest = rest * split.sign > 0

        return HStack(spacing: Spacing.s) {
            pill(title: L("Add item"), symbol: "plus", isEnabled: canAdd) {
                text.wrappedValue = current + " + "
            }
            .accessibilityHint("Adds another receipt line to \(name)")
            pill(title: hasRest ? L("Rest \(Money.format(rest, currency: currency, decimals: true))") : L("Rest"),
                 symbol: "arrow.down.to.line", isEnabled: hasRest) {
                let restText = Money.editableString(rest)
                if current.isEmpty || current.hasSuffix("+") {
                    text.wrappedValue = current.isEmpty ? restText : current + " " + restText
                } else {
                    text.wrappedValue = current + " + " + restText
                }
            }
            .accessibilityHint("Puts what is left of the total in \(name)")
        }
        .padding(.horizontal, Spacing.m)
    }

    private func pill(title: String, symbol: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(AppFont.body)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Theme.beige, in: Capsule())
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressableStyle())
        .disabled(!isEnabled)
    }
}

/// A thin bar for the receipt total, filled with a coloured piece per category as the parts are typed.
struct SplitBar: View {
    /// Each part's category colour (hex) and amount.
    let parts: [(colorHex: String, amount: Int)]
    let total: Int

    var body: some View {
        GeometryReader { geo in
            let shown = parts.filter { $0.amount > 0 }
            let partsTotal = shown.reduce(0) { $0 + $1.amount }
            // When the parts are too much, the bar is simply full.
            let whole = Double(max(total, partsTotal, 1))
            let gaps = CGFloat(max(shown.count - 1, 0)) * 2
            let usable = max(geo.size.width - gaps, 0)
            HStack(spacing: 2) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, part in
                    Rectangle()
                        .fill(Color(hex: part.colorHex))
                        .frame(width: max(usable * Double(part.amount) / whole, 3))
                }
                Spacer(minLength: 0)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .background(Theme.ink.opacity(0.08))
            .clipShape(Capsule())
            .animation(.easeOut(duration: 0.25), value: shown.map(\.amount))
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}
