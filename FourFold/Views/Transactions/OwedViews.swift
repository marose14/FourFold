import SwiftUI
import SwiftData

// Getting back part of what you paid (see `Owed`): the box on the price page, and the page for when you are paid back.

/// The part of an expense you get back, as typed on the price page.
struct OwedChoice {
    var isOn = false
    /// Can hold a sum, e.g. "120 + 80".
    var text = ""
    /// Where it is put. nil: the first account there is for it.
    var account: Account?

    /// nil when it is not a number. Empty is 0.
    var amountMinor: Int? { isOn ? SplitAmounts.evaluate(text) : 0 }

    func account(among accounts: [Account]) -> Account? {
        accounts.first { $0.id == account?.id } ?? accounts.first
    }
}

/// I GET SOME OF THIS BACK, under the price.
struct OwedPill: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            SummaryPill(title: L("I get some of this back"), symbol: "person.2.fill")
        }
        .buttonStyle(PressableStyle())
    }
}

/// The box for what you get back: the account it goes to, and the amount.
struct OwedRow: View {
    @Binding var owed: OwedChoice
    /// The accounts for it. With more than one, tap the name to change it.
    let accounts: [Account]
    let currency: String
    var isFocused: Binding<Bool>

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous)
        let account = owed.account(among: accounts)
        let symbol = Money.symbol(for: currency)

        HStack(spacing: Spacing.s) {
            SymbolBadge(symbol: account?.symbol ?? "person.2.fill", colorHex: account?.colorHex ?? Theme.beigeHex, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                name(of: account)
                Text("I get back")
                    .font(AppFont.tileSubtitle)
                    .foregroundStyle(Theme.ink.opacity(0.55))
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: Spacing.xs)
            VStack(alignment: .trailing, spacing: 1) {
                CalculatorField(text: $owed.text, font: AppFont.uiFont(size: 20), alignment: .right,
                                currencySymbol: symbol, isFocused: isFocused, shrinksToFit: true)
                    .accessibilityLabel("I get back")
                if Calculator.isExpression(owed.text) {
                    Text(owed.amountMinor.map { "= \(Money.format($0, currency: currency, decimals: true))" } ?? L("Not a number"))
                        .font(AppFont.tileSubtitle)
                        .monospacedDigit()
                        .foregroundStyle(owed.amountMinor == nil ? Theme.warningText : Theme.ink.opacity(0.55))
                }
            }
            .frame(minWidth: 70, maxWidth: 150)
            Text(symbol)
                .font(AppFont.body)
                .foregroundStyle(Theme.ink.opacity(0.6))
            Button {
                withAnimation(.easeOut(duration: 0.2)) { owed = OwedChoice() }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(AppFont.icon(18))
                    .foregroundStyle(Theme.ink.opacity(0.35))
                    .frame(width: 28, height: Size.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("I don't get anything back")
        }
        .foregroundStyle(Theme.ink)
        .padding(.leading, Spacing.s)
        .padding(.trailing, Spacing.xs)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .background(.white, in: shape)
        .overlay { shape.strokeBorder(isFocused.wrappedValue ? Theme.ink : .clear, lineWidth: 1.5) }
        .contentShape(shape)
        .onTapGesture { isFocused.wrappedValue = true }
    }

    @ViewBuilder
    private func name(of account: Account?) -> some View {
        if accounts.count > 1 {
            Menu {
                ForEach(accounts) { item in
                    Button(item.name) { owed.account = item }
                }
            } label: {
                HStack(spacing: Spacing.xxs) {
                    Text(account?.name ?? "").lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(AppFont.icon(11))
                }
                .font(AppFont.body)
                .foregroundStyle(Theme.ink)
            }
            .accessibilityHint("Change account")
        } else {
            Text(account?.name ?? "")
                .font(AppFont.body)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// Something you haven't got back yet: what it was, when, and how much is missing.
struct OwedItemRow: View {
    let item: Owed.Item
    let currency: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.transaction.displayTitle)
                    .lineLimit(1)
                Text(item.transaction.date, format: .dateTime.day().month(.abbreviated).year())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.format(item.leftMinor, currency: currency, decimals: true))
                    .monospacedDigit()
                if item.leftMinor != item.amountMinor {
                    Text("of \(Money.format(item.amountMinor, currency: currency, decimals: true))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// You got money back: tick what it was for, and it is moved to one of your other accounts.
struct PaidBackView: View {
    let account: Account
    /// The expense to start with. Otherwise you tick them yourself, unless there is only one.
    var transactionID: UUID? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.name)])
    private var accounts: [Account]

    @State private var chosen: Set<UUID> = []
    /// Follows what is ticked, and can be changed when you only got some of it.
    @State private var amountText = ""
    @State private var amountFocused = false
    @State private var target: Account?
    @State private var date = Date.now
    @State private var hasStarted = false

    private var currency: String { account.currencyCode }

    private var targets: [Account] {
        accounts.filter {
            !$0.isArchived && !$0.isOwedToMe && $0.id != account.id
                && Money.code(for: $0.currencyCode) == Money.code(for: currency)
        }
    }

    var body: some View {
        let waiting = Owed.waiting(in: account)
        let picked = waiting.filter { chosen.contains($0.id) }
        let owed = picked.reduce(0) { $0 + $1.leftMinor }
        let amount = Money.parse(amountText)

        StepSheet(title: L("I got paid back")) { dismiss() } content: {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: Spacing.l) {
                        items(waiting)
                        details
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, Spacing.l)
                }
                // Outside the list, so the calculator doesn't cover it.
                if let note = note(amount: amount, owed: owed) {
                    Text(note.text)
                        .font(.footnote)
                        .foregroundStyle(note.isWarning ? Theme.warningText : Theme.ink.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .padding(.bottom, Spacing.xs)
                }
                StepButton(action: StepAction(title: L("Save"), tint: Theme.green, font: AppFont.primaryButton,
                                              isEnabled: isRight(amount, owed: owed) && target != nil) {
                    guard let amount, let target else { return }
                    Owed.payBack(amount, for: picked, from: account, to: target, on: date, in: context)
                    context.saveOrWarn()
                    dismiss()
                })
                .padding(.bottom, Spacing.l)
            }
        }
        .onAppear {
            guard !hasStarted else { return }
            hasStarted = true
            let last = Preferences.lastAccountID(for: .income)
            target = targets.first { $0.id == last } ?? targets.first { $0.type == .checking } ?? targets.first
            if let transactionID {
                choose([transactionID], among: waiting)
            } else if waiting.count == 1 {
                choose(Set(waiting.map(\.id)), among: waiting)
            }
        }
    }

    private func isRight(_ amount: Int?, owed: Int) -> Bool {
        amount.map { $0 > 0 && $0 <= owed } ?? false
    }

    private func choose(_ ids: Set<UUID>, among waiting: [Owed.Item]) {
        chosen = ids
        let sum = waiting.filter { ids.contains($0.id) }.reduce(0) { $0 + $1.leftMinor }
        amountText = sum == 0 ? "" : Money.editableString(sum)
    }

    private func items(_ waiting: [Owed.Item]) -> some View {
        RowBox {
            HStack {
                Text("What was it for?")
                Spacer()
                if waiting.count > 1 {
                    let hasAll = chosen.count == waiting.count
                    Button(hasAll ? L("None") : L("All")) { choose(hasAll ? [] : Set(waiting.map(\.id)), among: waiting) }
                        .foregroundStyle(Theme.slate)
                }
            }
        } content: {
            ForEach(waiting) { item in
                let isChosen = chosen.contains(item.id)
                Button {
                    choose(chosen.symmetricDifference([item.id]), among: waiting)
                } label: {
                    HStack(spacing: Spacing.s) {
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 24))
                            .foregroundStyle(isChosen ? Theme.incomeArc : Theme.ink.opacity(0.25))
                        OwedItemRow(item: item, currency: currency)
                    }
                    .boxRow(divider: item.id != waiting.last?.id)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private var details: some View {
        RowBox {
            HStack {
                Text("Amount")
                Spacer()
                CalculatorField(text: $amountText, font: AppFont.uiFont(size: 20, weight: .semibold), alignment: .right,
                                currencySymbol: Money.symbol(for: currency), isFocused: $amountFocused, shrinksToFit: true)
                    .frame(maxWidth: 160)
                Text(Money.symbol(for: currency)).foregroundStyle(.secondary)
            }
            .boxRow(divider: true)
            .onTapGesture { amountFocused = true }
            HStack {
                Text("To account")
                Spacer()
                Picker("To account", selection: $target) {
                    if target == nil { Text("Choose…").tag(nil as Account?) }
                    AccountPickerRows(accounts: targets)
                }
                .labelsHidden()
            }
            .boxRow(divider: true)
            DatePicker("Date", selection: $date, displayedComponents: .date)
                .boxRow()
        }
    }

    private func note(amount: Int?, owed: Int) -> (text: String, isWarning: Bool)? {
        guard owed > 0 else { return (L("Tick what you got money back for."), false) }
        guard let amount, amount > 0 else { return nil }
        if amount > owed { return (L("That is more than what you were owed for this."), true) }
        if amount < owed {
            return (L("\(Money.format(owed - amount, currency: currency, decimals: true)) is still owed to you after this."), false)
        }
        return nil
    }
}
