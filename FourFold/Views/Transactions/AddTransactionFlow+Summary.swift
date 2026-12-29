import SwiftUI
import SwiftData

/// The last page: everything chosen so far, where each part can be tapped to change it.
extension AddTransactionFlow {
    // MARK: Summary

    /// Everything chosen so far; tap a part to change it.
    var summaryStep: some View {
        // Tells a recurring bill apart from a payment of it.
        StepPage(title: isBillSetup ? L("Recurring bill") : nil) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if case .payBill(let bill, let due) = purpose {
                        VStack(spacing: Spacing.xxs) {
                            Text(bill.displayName(in: categories))
                                .font(AppFont.title)
                            Text("Due \(due.text(.dateTime.day().month(.wide)))")
                                .font(AppFont.body)
                                .foregroundStyle(Theme.ink.opacity(0.6))
                        }
                    }
                    if !isTransfer { summaryAccountAndCategories }
                    summaryAmount
                    if let owedMinor, owedMinor > 0 { summaryOwed(owedMinor) }
                    if kind == .income && !isTransfer { summaryGiving }
                    summaryDate
                    if isTransfer { summaryTransferAccounts }
                    if canHaveReceipt {
                        summaryReceipt
                    }
                    if showsPayee { payeeField }
                    noteField
                }
                .foregroundStyle(Theme.ink)
                .padding(.vertical, Spacing.l)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: noteFocused) { _, focused in
                // Keep the description box above the keyboard while typing.
                // (after the keyboard has slid up, so the scroll view knows its new height).
                guard focused else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    withAnimation { proxy.scrollTo("note", anchor: .bottom) }
                }
            }
            .onChange(of: payeeFocused) { _, focused in
                guard focused else {
                    withAnimation { addsPayee = false }
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    // The description is right below it, so both are in view.
                    withAnimation { proxy.scrollTo("note", anchor: .bottom) }
                }
            }
            }
        }
    }

    /// Where the money came from → where it went, each tappable to change it: the account and the categories
    /// of an expense, or the other way around for an income.
    private var summaryAccountAndCategories: some View {
        HStack(spacing: Spacing.s) {
            if kind == .income {
                summaryCategories
                if account != nil {
                    SummaryArrow()
                    summaryAccount
                }
            } else {
                if account != nil {
                    summaryAccount
                    // Money back goes the other way.
                    SummaryArrow(pointsLeft: (amountMinor ?? 0) < 0)
                }
                summaryCategories
            }
        }
        .padding(.horizontal, Spacing.screen)
    }

    @ViewBuilder
    private var summaryCategories: some View {
        if showsParts { summaryParts } else { summaryCategory }
    }

    /// Several categories, each with its part.
    private var showsParts: Bool { isDividing || savedParts != nil }

    /// A divided amount: each category with its part, two to a row. Tap to change.
    private var summaryParts: some View {
        let parts = savedParts ?? (leavesPriceOpen ? chosen.map { (category: Optional($0), amountMinor: 0) } : split.parts)
        let rows = stride(from: 0, to: parts.count, by: 2).map { Array(parts[$0..<min($0 + 2, parts.count)]) }
        return Button { change(.category) } label: {
            VStack(spacing: Spacing.m) {
                ForEach(rows.indices, id: \.self) { row in
                    HStack(alignment: .top, spacing: Spacing.xs) {
                        ForEach(rows[row].indices, id: \.self) { index in
                            let part = rows[row][index]
                            VStack(spacing: Spacing.xs) {
                                CircleTile(symbol: part.category?.symbol ?? "questionmark",
                                           title: part.category?.name ?? L("No category"),
                                           colorHex: part.category?.colorHex ?? Theme.beigeHex,
                                           titleInset: Spacing.xs)
                                if !leavesPriceOpen {
                                    Text(Money.format(part.amountMinor, currency: currency, decimals: true))
                                        .font(AppFont.body)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                            }
                            .frame(maxWidth: 92)
                        }
                    }
                }
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Change categories")
    }

    /// Incomes: what is left after giving, and the share to give away.
    private var summaryGiving: some View {
        Button { change(.amount) } label: {
            if leavesPriceOpen {
                StatBox(label: L("Give away \(percentText)"), value: L("Each time"),
                        tint: Theme.givingBox, height: Size.pillHeight)
                    .frame(width: Size.pillWidth * 1.4)
            } else {
                givingSplit(giveLabel: L("Give away \(percentText)"))
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Change how much to give away")
    }

    /// Your own share and what you get back. For a saved expense also whether you got it, or a button for when you do.
    private func summaryOwed(_ back: Int) -> some View {
        VStack(spacing: Spacing.m) {
            Button { change(.amount) } label: {
                HStack(spacing: Spacing.m) {
                    StatBox(label: L("My share"), value: Money.format((amountMinor ?? 0) - back, currency: currency, decimals: true),
                            tint: Theme.givingBox, height: Size.pillHeight)
                    StatBox(label: owedAccount?.name ?? "", value: Money.format(back, currency: currency, decimals: true),
                            tint: Theme.givingBox, height: Size.pillHeight)
                }
                .frame(maxWidth: Size.pillWidth * 2 + Spacing.m)
                .padding(.horizontal, Spacing.screen)
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Change how much you get back")
            if let saved = savedOwed {
                if saved.leftMinor < saved.amountMinor {
                    Text(saved.leftMinor == 0 ? L("Paid back ✓")
                         : L("\(Money.format(saved.leftMinor, currency: currency, decimals: true)) not paid back yet"))
                        .font(AppFont.caption)
                        .foregroundStyle(saved.leftMinor == 0 ? Theme.okText : Theme.ink.opacity(0.7))
                }
                if saved.leftMinor > 0 {
                    Button { gettingPaidBack = true } label: {
                        SummaryPill(title: L("I got paid back"), symbol: "arrow.uturn.backward")
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }

    private var summaryCategory: some View {
        Button { change(.category) } label: {
            CircleTile(symbol: category?.symbol ?? "questionmark",
                       title: category?.name ?? L("No category"),
                       colorHex: category?.colorHex ?? Theme.beigeHex)
                .frame(width: Size.circleTile)
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Change category")
    }

    private var summaryAmount: some View {
        Button { change(.amount) } label: {
            SummaryAmount(text: leavesPriceOpen ? L("Price varies") : Money.format(amountMinor ?? Money.parse(amountText) ?? 0, currency: currency, decimals: true),
                          font: leavesPriceOpen ? AppFont.stepTitle : AppFont.display)
        }
        .accessibilityHint("Change amount")
    }

    /// The receipt and who was paid, or a button to add a receipt.
    @ViewBuilder
    private var summaryReceipt: some View {
        if let receipt {
            VStack(spacing: Spacing.s) {
                if unsortedCount > 0 {
                    Text(unsortedCount == 1 ? "1 item needs a category before you can save."
                                            : "\(unsortedCount) items need a category before you can save.")
                        .font(AppFont.caption)
                        .foregroundStyle(Theme.warningText)
                } else if followsItems, items.isFarFromTotal {
                    Text("The items add up to \(Money.format(items.itemsSum, currency: currency, decimals: true)). Is the total right?")
                        .font(AppFont.caption)
                        .foregroundStyle(Theme.warningText)
                } else if filledInFromReceipt {
                    Text("Filled in from the receipt. Check that it's right.")
                        .font(AppFont.caption)
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
                ReceiptCard(id: receipt.id, load: { receipt }) {
                    withAnimation {
                        self.receipt = nil
                        items = []
                    }
                }
                .padding(.leading, Spacing.s)
                .padding(.vertical, Spacing.xs)
                .background(.white, in: RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous))
                .padding(.horizontal, Spacing.screen)
                if !items.isEmpty {
                    Button { itemList = ItemList() } label: { SummaryPill(title: unsortedCount > 0 ? L("Sort the items") : L("Check the items"), symbol: "list.bullet") }
                        .buttonStyle(PressableStyle())
                }
            }
        } else if !isEditing {   // else it is in the menu
            ReceiptPicker(onPick: scan) {
                SummaryPill(title: L("Add receipt"), symbol: "doc.text.viewfinder")
            }
        }
    }

    /// Who was paid (or who paid you), when there is something to show, to keep the page short.
    /// It is added from the menu of a saved transaction, or comes with the receipt of a new one.
    var showsPayee: Bool {
        if isEditing { return addsPayee || payeeFocused || !payee.isEmpty }
        return isTransaction && canHaveReceipt && (receipt != nil || !payee.isEmpty)
    }

    private var payeeField: some View {
        TextField(kind == .income ? "From, e.g. your employer" : "Paid to, e.g. Rema 1000", text: $payee)
            .focused($payeeFocused)
            .submitLabel(.done)
            .modifier(SummaryFieldStyle(isFocused: payeeFocused))
            .padding(.bottom, -Spacing.s)   // closer to the description than to the receipt
            .accessibilityLabel(kind == .income ? "From" : "Paid to")
    }

    /// "Add a description" box, e.g. "Birthday present for Anna". Grows to a few lines.
    private var noteField: some View {
        TextField(isBillSetup ? "Add a description, e.g. \(isTransfer ? L("Savings") : kind == .income ? L("Salary") : "Netflix")"
                              : "Add a description",
                  text: $note, axis: .vertical)
            .lineLimit(1...4)
            .focused($noteFocused)
            .submitLabel(.done)
            .modifier(SummaryFieldStyle(isFocused: noteFocused))
            .padding(.bottom, Spacing.s)
            .id("note")
            .onChange(of: note) { _, text in
                // Return closes the keyboard instead of starting a new line.
                if text.hasSuffix("\n") {
                    note = String(text.dropLast())
                    noteFocused = false
                }
            }
            .accessibilityLabel("Description")
    }

    private var summaryDate: some View {
        Button { change(.date) } label: {
            if isBillSetup {
                DateBadge(date: date, title: frequency.title(from: date),
                          subtitle: L("Starting \(date.text(.dateTime.day().month(.wide).year()))"))
            } else {
                DateBadge(date: date, title: date.heading(.dateTime.weekday(.wide)),
                          subtitle: date.heading(.dateTime.month(.wide).year()))
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(isBillSetup
                            ? "\(frequency.title(from: date)), \(L("Starting \(date.text(.dateTime.day().month(.wide).year()))"))"
                            : date.heading(.dateTime.weekday(.wide).day().month(.wide).year()))
        .accessibilityHint(isBillSetup ? "Change starting date and how often" : "Change date")
    }

    @ViewBuilder
    private var summaryAccount: some View {
        if let account {
            Button {
                if skipsAccount { choosingAccount = true } else { change(.account) }
            } label: {
                AccountTile(account: account)
                    .id(savedOwed?.leftMinor)   // shows the new balance once you are paid back
                    .frame(width: showsParts ? 110 : 120)
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Change account")
        }
    }

    /// Transfers: FROM → TO, each tile tappable to change it.
    private var summaryTransferAccounts: some View {
        HStack(alignment: .bottom, spacing: Spacing.s) {
            transferTile(label: L("From"), account: account, step: .account)
            SummaryArrow()
                .padding(.bottom, 40)
            transferTile(label: L("To"), account: toAccount, step: .toAccount)
        }
    }

    @ViewBuilder
    private func transferTile(label: String, account: Account?, step target: Step) -> some View {
        VStack(spacing: Spacing.xs) {
            SectionHeader(text: label)
            Button { change(target) } label: {
                if let account {
                    AccountTile(account: account)
                        .frame(width: 120)
                } else {
                    Text("Choose")
                        .font(AppFont.body)
                        .frame(width: 120, height: Size.tileHeight)
                        .background(Theme.beige, in: RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
                }
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("\(label) \(account?.name ?? L("account"))")
            .accessibilityHint("Change account")
        }
    }
}

/// The white boxes for text on the summary page.
private struct SummaryFieldStyle: ViewModifier {
    let isFocused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous)
        content
            .font(AppFont.body)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .frame(minHeight: 48)
            .background(.white, in: shape)
            .overlay {
                shape.strokeBorder(Theme.ink.opacity(isFocused ? 0.8 : 0.12), lineWidth: isFocused ? 1.5 : 1)
            }
            .padding(.horizontal, Spacing.screen)
    }
}
