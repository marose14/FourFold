import SwiftUI
import SwiftData

/// The pages before the summary: expense, income or transfer, categories, amount, date and accounts.
extension AddTransactionFlow {
    // MARK: Steps

    var kindStep: some View {
        StepPage {
            VStack(spacing: Spacing.xl) {
                BigButton(title: L("Expense"), tint: Theme.liabilityTile, height: Size.choiceButtonHeight,
                          smallestHeight: Size.primaryButtonHeight,
                          isSelected: hasChosenKind && !isTransfer && kind == .expense) {
                    choose(.expense)
                }
                BigButton(title: L("Income"), tint: Theme.assetTile, height: Size.choiceButtonHeight,
                          smallestHeight: Size.primaryButtonHeight,
                          isSelected: hasChosenKind && !isTransfer && kind == .income) {
                    choose(.income)
                }
                BigButton(title: L("Transfer"), tint: Theme.beige, height: Size.choiceButtonHeight,
                          smallestHeight: Size.primaryButtonHeight,
                          isSelected: hasChosenKind && isTransfer) {
                    chooseTransfer()
                }
                if isTransaction {
                    ReceiptPicker(onPick: scan) {
                        Label("SCAN RECEIPT", systemImage: "doc.text.viewfinder")
                            .font(AppFont.button)
                            .tracking(Tracking.caps)
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: Size.buttonMaxWidth, minHeight: Size.primaryButtonHeight)
                            .background(Theme.beige, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
                    }
                    .accessibilityLabel("Scan receipt")
                }
            }
            .padding(.horizontal, Spacing.xl)
        }
    }

    /// The scan icon at the top right of the category and price steps.
    @ViewBuilder
    var scanButton: some View {
        if canHaveReceipt && receipt == nil && before == nil && !isEditing {
            ReceiptPicker(onPick: scan) { ToolbarIcon(symbol: "doc.text.viewfinder") }
                .accessibilityLabel("Scan receipt")
        }
    }

    var categoryStep: some View {
        StepPage {
            ScrollView {
                let shown = openedParent.map { sortedChildren(of: $0) } ?? topCategories
                VStack(spacing: Spacing.m) {
                    if let openedParent {
                        allCategoriesButton(from: openedParent)
                    }
                    chosenSummary
                    CategoryGrid(categories: shown, showsBadges: openedParent == nil,
                                 selectedIDs: selectedCategoryIDs(among: shown)) { tapped in
                        if openedParent == nil, !sortedChildren(of: tapped).isEmpty {
                            withAnimation { openedParent = tapped }
                        } else {
                            toggle(tapped)
                        }
                    } onAdd: {
                        addingCategory = NewCategoryRequest(kind: kind, parent: openedParent)
                    }
                }
                .padding(Spacing.screen)
            }
        }
        .sensoryFeedback(.selection, trigger: chosen.map(\.id))
    }

    /// ‹ FOOD, above the sub-categories: back to all the categories.
    private func allCategoriesButton(from parent: MoneyCategory) -> some View {
        Button {
            withAnimation { openedParent = nil }
        } label: {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "chevron.left")
                    .font(AppFont.icon(17, weight: .semibold))
                Text(parent.name.uppercased())
                    .font(AppFont.stepTitle)
                    .tracking(Tracking.caps)
            }
            .foregroundStyle(Theme.ink)
            .frame(minHeight: Size.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Back to all categories")
    }

    /// "Choose one or more" until something is picked, then the picks ("Groceries, Household").
    private var chosenSummary: some View {
        Text(chosen.isEmpty
             ? L("Choose one or more")
             : chosen.map(\.name).joined(separator: ", "))
            .font(AppFont.caption)
            .tracking(chosen.isEmpty ? Tracking.caps : 0)
            .foregroundStyle(Theme.ink.opacity(chosen.isEmpty ? 0.5 : 0.75))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: .infinity)
            .animation(.easeOut(duration: 0.15), value: chosen.map(\.id))
    }

    var amountStep: some View {
        // When dividing, the TOTAL row takes the title's place, leaving room for the category boxes.
        // So does the button for what you get back, when the calculator leaves little room (iPhone SE).
        let hidesTitle = (isDividing && !leavesPriceOpen && !editsItemsTotal) || (amountPageIsTight && canGetBack)
        return StepPage(title: hidesTitle ? nil : (kind == .income || isTransfer ? L("Amount") : L("Price")),
                 titleInset: kind == .income && !isTransfer ? Spacing.m : 0) {
            VStack(spacing: Spacing.s) {
                if isBillSetup {
                    priceTypePicker
                }
                if leavesPriceOpen {
                    variesNote
                } else if isDividing && !editsItemsTotal {
                    SplitAmountsEditor(totalText: $amountText, partTexts: $partTexts,
                                       categories: chosen, currency: currency, allowsNegative: allowsNegative,
                                       owed: canGetBack ? $owed : nil, owedAccounts: owedAccounts,
                                       isOpen: isOnAmount)
                        .padding(.top, kind == .income ? Spacing.m : 0)   // below GIVE AWAY
                } else {
                    singleAmount
                }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.height < 200 } action: { amountPageIsTight = $0 }
        .onChange(of: amountFocused) { _, focused in
            // The calculator's own DONE is enough when only the price is being changed.
            // Not when there is also a part you get back to look at.
            if !focused, before != nil, step == .amount, !isBillSetup, kind == .expense, !owed.isOn { forward() }
        }
    }

    /// Bills: FIXED PRICE or VARIES, side by side.
    private var priceTypePicker: some View {
        HStack(spacing: Spacing.xxs) {
            priceTypeButton(isTransfer || kind == .income ? L("Fixed amount") : L("Fixed price"), isOn: !priceVaries) { priceVaries = false }
            priceTypeButton(L("Varies"), isOn: priceVaries) {
                priceVaries = true
                amountFocused = false
            }
        }
        .padding(Spacing.xxs)
        .background(.white, in: Capsule())
        .overlay { Capsule().strokeBorder(Theme.ink.opacity(0.08)) }
        .padding(.top, Spacing.s)
        .sensoryFeedback(.selection, trigger: priceVaries)
    }

    private func priceTypeButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { action() }
        } label: {
            Text(title.uppercased())
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .foregroundStyle(Theme.ink.opacity(isOn ? 1 : 0.55))
                .frame(width: 128, height: 36)
                .background(isOn ? Theme.beige : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Shown instead of the amount when a bill's price varies.
    private var variesNote: some View {
        VStack(spacing: Spacing.s) {
            Spacer()
            Image(systemName: "pencil.and.list.clipboard")
                .font(AppFont.icon(34, weight: .regular))
                .foregroundStyle(Theme.slate)
            Text(isTransfer ? "You type in the amount each time, or plan it ahead in the bills calendar."
                            : "You type in the price each time, or plan it ahead in the bills calendar.")
                .font(AppFont.body)
                .foregroundStyle(Theme.ink.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.xl)
            Spacer()
            Spacer()
        }
    }

    /// The gaps shrink when the calculator is open. On a phone too small for all of it, this part scrolls,
    /// so that the top of the page is never pushed up under the clock.
    private var singleAmount: some View {
        GeometryReader { space in
            ScrollViewReader { scroller in
                singleAmountScroll(height: space.size.height)
                    // On a small phone the box would otherwise open below the edge.
                    .onChange(of: [owedFocused ? 1 : 0, space.size.height]) {
                        guard owedFocused else { return }
                        withAnimation(.easeOut(duration: 0.2)) { scroller.scrollTo("owed", anchor: .bottom) }
                    }
            }
        }
    }

    private func singleAmountScroll(height: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: amountPageIsTight ? 0 : Spacing.xs)
                AmountField(text: $amountText,
                            currencySymbol: Money.symbol(for: currency),
                            focused: $amountFocused)
                if (amountMinor ?? 0) < 0 {
                    MoneyBackNote()
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Spacing.xl)
                        .padding(.top, Spacing.m)
                }
                if kind == .income && !isTransfer {
                    givingSplit(giveLabel: L("Give away"))
                        .padding(.top, Spacing.l)
                }
                if canGetBack {
                    owedPart
                        .padding(.top, amountPageIsTight ? Spacing.xs : Spacing.m)
                        .padding(.horizontal, Spacing.m)
                        .id("owed")
                }
                Spacer(minLength: amountPageIsTight ? 0 : Spacing.xs)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// I GET SOME OF THIS BACK, or the box for how much once it is tapped.
    @ViewBuilder
    private var owedPart: some View {
        if owed.isOn {
            VStack(spacing: Spacing.xxs) {
                OwedRow(owed: $owed, accounts: owedAccounts, currency: currency, isFocused: $owedFocused)
                HStack(spacing: Spacing.m) {
                    let note = owedNote
                    Text(note.text)
                        .font(AppFont.caption)
                        .monospacedDigit()
                        .foregroundStyle(note.isWarning ? Theme.warningText : Theme.ink.opacity(0.7))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    owedShortcut(L("Half")) { ($0 + 1) / 2 }
                    owedShortcut(L("All of it")) { $0 }
                }
                .padding(.horizontal, Spacing.s)
            }
        } else {
            OwedPill {
                withAnimation(.easeOut(duration: 0.2)) { owed.isOn = true }
                owedFocused = true
                amountFocused = false
            }
        }
    }

    private var owedNote: (text: String, isWarning: Bool) {
        guard let back = owedMinor, back >= 0 else { return (L("Not a number"), true) }
        guard let price = Money.parse(amountText), price > 0 else { return (L("Type the whole price above"), false) }
        if back > price { return (L("That is more than the price"), true) }
        if back == 0 { return (L("How much do you get back?"), false) }
        return (L("Your share: \(Money.format(price - back, currency: currency, decimals: true))"), false)
    }

    private func owedShortcut(_ title: String, part: @escaping (Int) -> Int) -> some View {
        Button {
            if let price = Money.parse(amountText), price > 0 { owed.text = Money.editableString(part(price)) }
        } label: {
            Text(title)
                .font(AppFont.caption)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, Spacing.s)
                .frame(minHeight: 32)
                .background(Theme.beige, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    /// GIVE AWAY 10% ✎, tap to change the percent for this income.
    var givePercentButton: some View {
        Button {
            givePercentText = TransactionEditor.percentString(givePercent)
            editingGivePercent = true
        } label: {
            StatBox(label: L("Give away"), value: percentText, tint: Theme.givingBox,
                    trailingSymbol: "pencil", height: Size.pillHeight)
                .frame(width: Size.pillWidth)
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Change how much of this income to give away")
    }

    /// What stays (e.g. "Salary") and what goes to the giving bucket, as the amount is typed.
    func givingSplit(giveLabel: String) -> some View {
        HStack(spacing: Spacing.m) {
            StatBox(label: category?.name ?? L("Income"), value: Money.format(keepAmount, currency: currency),
                    tint: Theme.givingBox, height: Size.pillHeight)
            StatBox(label: giveLabel, value: Money.format(giveAmount, currency: currency),
                    tint: Theme.givingBox, height: Size.pillHeight)
        }
        .frame(maxWidth: Size.pillWidth * 2 + Spacing.m)
        .padding(.horizontal, Spacing.screen)
    }

    var percentText: String { "\(TransactionEditor.percentString(givePercent))%" }

    var dateStep: some View {
        StepPage(title: isBillSetup ? L("Starting date") : L("Date")) {
            VStack(spacing: Spacing.m) {
                Spacer()
                DateCard(date: $date)
                if isBillSetup {
                    FrequencyPicker(frequency: $frequency, start: date) { customizingFrequency = true }
                        .padding(.horizontal, Spacing.screen)
                }
                Spacer()
            }
        }
    }

    var accountStep: some View {
        StepPage(title: isTransfer ? L("From account") : L("Choose account")) {
            accountGrid(selected: account?.id) { item in
                account = item
                accountIsFixed = true
                if isTransfer {
                    if toAccount?.id == item.id { toAccount = nil }
                    if before != nil, toAccount != nil { go(to: .summary) } else { go(to: .toAccount) }
                } else {
                    go(to: .summary)
                }
            }
        }
    }

    /// The accounts to choose from when there is no step for it.
    var accountSheet: some View {
        StepSheet(title: L("Choose account")) { choosingAccount = false } content: {
            accountGrid(selected: account?.id) { item in
                account = item
                accountIsFixed = true
                choosingAccount = false
            }
        }
    }

    /// Transfers: where the money goes. The FROM account can't be picked again.
    var toAccountStep: some View {
        StepPage(title: L("To account")) {
            if activeAccounts.contains(where: { $0.id != account?.id }) {
                accountGrid(selected: toAccount?.id, excluding: account?.id) { item in
                    toAccount = item
                    go(to: .summary)
                }
            } else {
                Text("You need another account to transfer to. Add one on the Accounts page.")
                    .font(AppFont.body)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Spacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// The active accounts in their sections (`AccountGroup`) as tiles.
    private func accountGrid(selected: UUID?, excluding excluded: UUID? = nil,
                             onPick: @escaping (Account) -> Void) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                ForEach(AccountGroup.allCases) { group in
                    let items = activeAccounts.filter { $0.type.group == group && $0.id != excluded }
                    if !items.isEmpty {
                        TileSection(title: group.title, items: items) { item in
                            Button {
                                onPick(item)
                            } label: {
                                AccountTile(account: item, isSelected: item.id == selected)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
            }
            .padding(Spacing.screen)
            .padding(.top, Spacing.l)
        }
    }
}
