import SwiftUI
import SwiftData

/// Adding an expense or income one step at a time:
/// expense or income → categories → amount → date → account → summary → save.
///
/// Swipe left (or NEXT) to go on once the step has a value, swipe right (or the arrow) to go back.
/// Tapping a choice (expense/income, account) also goes on straight away. Categories are
/// different: tap one or more, then NEXT. With several, the price page divides the total
/// across them (see `SplitAmountsEditor`); it is still one transaction on the account.
/// For income, part of the amount (10% by default) is set aside in the giving bucket.
/// The account remembers: a new expense or income starts on the account used for the last one.
/// Editing an existing transaction still uses `TransactionEditor`.
///
/// The same steps set up a recurring bill (`Purpose.newBill` / `.editBill`): the date is the
/// starting date, the price can be fixed or vary, and the summary asks for a name. Paying a bill
/// (`.payBill`) opens the flow filled in from the bill, on the summary (or on the price when it varies).
struct AddTransactionFlow: View {
    enum Purpose {
        case transaction
        case newBill
        case editBill(RecurringBill)
        /// Pay one month of a bill; `due` is that month's due date.
        case payBill(RecurringBill, due: Date)
    }

    enum Step: Int, Comparable {
        case kind, category, amount, date, account, summary

        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.name)])
    private var accounts: [Account]
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]

    /// The step the flow opened on; going back from it closes the flow.
    private let firstStep: Step
    private let purpose: Purpose

    @State private var step: Step
    @State private var movingForward = true
    @State private var kind: CategoryKind
    /// False until expense or income has been picked, so NEXT/swipe waits for a choice.
    @State private var hasChosenKind: Bool
    /// The chosen categories, in the order they were tapped.
    @State private var chosen: [MoneyCategory]
    /// When a category with sub-categories is tapped, its sub-categories are shown.
    @State private var openedParent: MoneyCategory?
    /// The amount, or the receipt total when the purchase is divided across categories.
    @State private var amountText = ""
    /// Each chosen category's part of a divided purchase, as typed ("25 + 12").
    @State private var partTexts: [UUID: String] = [:]
    @State private var date = Date.now
    @State private var account: Account?
    /// True when the account came from the caller or was picked here, so it is not replaced
    /// by the remembered account when switching between expense and income.
    @State private var accountIsFixed: Bool
    /// Incomes: the share set aside for giving, in percent.
    @State private var givePercent = Preferences.givePercent
    @State private var editingGivePercent = false
    @State private var givePercentText = ""
    @State private var addingCategory: NewCategoryRequest?
    @FocusState private var amountFocused: Bool
    /// Optional description, typed on the summary page (stored as the transaction's note).
    @State private var note = ""
    @FocusState private var noteFocused: Bool
    /// Recurring bills: whether the price changes from month to month.
    /// (A bill's title is its description, e.g. "Netflix".)
    @State private var priceVaries = false
    /// Bills are filled in once the categories and accounts have loaded.
    @State private var didPrefill = false

    /// - Parameters:
    ///   - kind: skip the "expense or income" question.
    ///   - presetCategory: skip straight to the amount (e.g. "+" on the Left to give page).
    ///   - presetAccount: the account chosen to start with.
    init(kind: CategoryKind? = nil, presetCategory: MoneyCategory? = nil, presetAccount: Account? = nil) {
        let start: Step = presetCategory != nil ? .amount : (kind != nil ? .category : .kind)
        firstStep = start
        _step = State(initialValue: start)
        _kind = State(initialValue: presetCategory?.kind ?? kind ?? .expense)
        _hasChosenKind = State(initialValue: presetCategory != nil || kind != nil)
        _chosen = State(initialValue: presetCategory.map { [$0] } ?? [])
        _account = State(initialValue: presetAccount)
        _accountIsFixed = State(initialValue: presetAccount != nil)
        purpose = .transaction
    }

    /// Set up a recurring bill, change one, or pay one month of it.
    init(purpose: Purpose) {
        self.purpose = purpose
        let start: Step
        switch purpose {
        case .transaction, .newBill: start = .kind
        case .editBill: start = .summary
        case .payBill(let bill, let due):
            // Straight to SAVE when the month's price is known (and, for a divided bill, its parts too).
            let partsKnown = bill.parts.count <= 1 || bill.plannedPrice(for: due) == nil
            start = bill.price(for: due) != nil && partsKnown ? .summary : .amount
        }
        firstStep = start
        _step = State(initialValue: start)
        let bill: RecurringBill? = {
            switch purpose {
            case .editBill(let bill), .payBill(let bill, _): return bill
            default: return nil
            }
        }()
        _kind = State(initialValue: bill?.categoryKind ?? .expense)
        _hasChosenKind = State(initialValue: bill != nil)
        _chosen = State(initialValue: [])
        _account = State(initialValue: nil)
        _accountIsFixed = State(initialValue: bill != nil)
    }

    /// Setting up or changing a recurring bill (not paying one).
    private var isBillSetup: Bool {
        switch purpose {
        case .newBill, .editBill: return true
        default: return false
        }
    }

    /// The price is left open: a bill whose price varies (being set up).
    private var leavesPriceOpen: Bool { isBillSetup && priceVaries }

    // MARK: Derived values

    /// SAVE button colour: pink for expenses, beige for income (as in Figma).
    private var saveTint: Color { kind == .income ? Theme.beige : Theme.liabilityTile }

    private var giveAmount: Int { Giving.share(of: amountMinor ?? 0, percent: givePercent) }
    private var keepAmount: Int { (amountMinor ?? 0) - giveAmount }

    /// The one category, when only one is chosen.
    private var category: MoneyCategory? { chosen.count == 1 ? chosen.first : nil }

    /// True when the purchase is divided across several categories.
    private var isDividing: Bool { chosen.count > 1 }

    private var split: SplitAmounts {
        SplitAmounts(categories: chosen, totalText: amountText, partTexts: partTexts)
    }

    /// The transaction's amount (for a divided purchase: the total, once the parts add up).
    private var amountMinor: Int? {
        if isDividing {
            let split = split
            return split.isReady ? split.total : nil
        }
        guard let value = Money.parse(amountText), value > 0 else { return nil }
        return value
    }

    private var currency: String { account?.currencyCode ?? "NOK" }

    private var activeAccounts: [Account] { accounts.filter { !$0.isArchived } }

    private var topCategories: [MoneyCategory] {
        categories.filter { $0.kind == kind && $0.parent == nil && !$0.isArchived }
    }

    /// Progress bar: category ¼, amount ½, date ¾, account full. Hidden on the first and last screen.
    private var progress: Double? {
        switch step {
        case .kind, .summary: return nil
        default: return Double(step.rawValue) / 4
        }
    }

    /// Whether the current step has a value, so NEXT and swiping left can go on.
    private var canGoForward: Bool {
        switch step {
        case .kind: return hasChosenKind
        case .category: return !chosen.isEmpty
        case .amount: return amountMinor != nil || leavesPriceOpen
        case .date: return true
        case .account: return account != nil
        case .summary: return false
        }
    }

    /// The NEXT button at the bottom of a step.
    private var next: StepAction {
        StepAction(isEnabled: canGoForward, action: forward)
    }

    // MARK: Body

    var body: some View {
        ZStack {
            currentStep
                .id(step)
                .transition(.asymmetric(
                    insertion: .move(edge: movingForward ? .trailing : .leading),
                    removal: .move(edge: movingForward ? .leading : .trailing)))
        }
        .background(Theme.background.ignoresSafeArea())
        .simultaneousGesture(swipe)
        .sheet(item: $addingCategory) { request in
            CategoryEditor(kind: request.kind, parent: request.parent)
        }
        .alert("Give away", isPresented: $editingGivePercent) {
            TextField("Percent", text: $givePercentText)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let value = Double(givePercentText.replacingOccurrences(of: ",", with: ".")) {
                    givePercent = min(max(value, 0), 100)
                }
            }
        } message: {
            Text("How many percent of this income to set aside for giving.")
        }
        .onAppear {
            prefillFromBill()
            if account == nil { account = startAccount(for: kind) }
        }
    }

    /// Fills in the steps from the bill being changed or paid.
    private func prefillFromBill() {
        guard !didPrefill else { return }
        didPrefill = true
        let bill: RecurringBill
        switch purpose {
        case .transaction, .newBill: return
        case .editBill(let b):
            bill = b
            priceVaries = !b.hasFixedPrice
            date = b.startDate
        case .payBill(let b, let due):
            bill = b
            // Paying early (before the due date) is dated today.
            date = min(due, Calendar.current.startOfDay(for: .now)) == due ? due : .now
        }
        kind = bill.categoryKind
        chosen = bill.categories(in: categories)
        account = activeAccounts.first { $0.id == bill.accountID }
        givePercent = bill.givePercent
        // Bills made before the name field was removed keep their name as the description.
        note = bill.note.isEmpty ? bill.name : bill.note
        let monthPrice: Int? = {
            if case .payBill(_, let due) = purpose { return bill.price(for: due) }
            return bill.amountMinor
        }()
        if let total = monthPrice {
            amountText = Money.editableString(total)
            // The saved parts only fit the bill's usual price; a month with its own price is divided anew.
            if chosen.count > 1, total == bill.amountMinor {
                for part in bill.parts where part.amountMinor > 0 {
                    partTexts[part.categoryID] = Money.editableString(part.amountMinor)
                }
            }
        }
    }

    @ViewBuilder
    private var currentStep: some View {
        switch step {
        case .kind: kindStep
        case .category: categoryStep
        case .amount: amountStep
        case .date: dateStep
        case .account: accountStep
        case .summary: summaryStep
        }
    }

    // MARK: Steps

    private var kindStep: some View {
        StepScreen(title: nil, progress: progress, bottomAction: next, onBack: back) {
            VStack(spacing: Spacing.xl * 2) {
                BigButton(title: "Expense", tint: Theme.liabilityTile, height: Size.choiceButtonHeight,
                          isSelected: hasChosenKind && kind == .expense) {
                    choose(.expense)
                }
                BigButton(title: "Income", tint: Theme.assetTile, height: Size.choiceButtonHeight,
                          isSelected: hasChosenKind && kind == .income) {
                    choose(.income)
                }
            }
            .padding(.horizontal, Spacing.xl)
        }
    }

    private var categoryStep: some View {
        StepScreen(title: openedParent?.name, progress: progress, bottomAction: next, onBack: back) {
            ScrollView {
                let shown = openedParent.map { [$0] + sortedChildren(of: $0) } ?? topCategories
                VStack(spacing: Spacing.m) {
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

    /// "Choose one or more" until something is picked, then the picks ("Groceries, Household").
    private var chosenSummary: some View {
        Text(chosen.isEmpty
             ? "Choose one or more"
             : chosen.map(\.name).joined(separator: ", "))
            .font(AppFont.caption)
            .tracking(chosen.isEmpty ? Tracking.caps : 0)
            .foregroundStyle(Theme.ink.opacity(chosen.isEmpty ? 0.5 : 0.75))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: .infinity)
            .animation(.easeOut(duration: 0.15), value: chosen.map(\.id))
    }

    private var amountStep: some View {
        // When dividing, the TOTAL row takes the title's place, leaving room for the category boxes.
        StepScreen(title: isDividing && !leavesPriceOpen ? nil : (kind == .income ? "Amount" : "Price"),
                   progress: progress, bottomAction: next, onBack: back) {
            VStack(spacing: Spacing.s) {
                if isBillSetup {
                    priceTypePicker
                }
                if leavesPriceOpen {
                    variesNote
                } else if isDividing {
                    SplitAmountsEditor(totalText: $amountText, partTexts: $partTexts,
                                       categories: chosen, currency: currency)
                } else {
                    singleAmount
                }
            }
        } accessory: {
            if kind == .income {
                givePercentButton
            }
        }
        .onAppear { if !isDividing { amountFocused = true } }
    }

    /// Bills: FIXED PRICE or VARIES, side by side.
    private var priceTypePicker: some View {
        HStack(spacing: Spacing.xxs) {
            priceTypeButton("Fixed price", isOn: !priceVaries) { priceVaries = false }
            priceTypeButton("Varies", isOn: priceVaries) {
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
            Text("You type in the price each month when you pay it.")
                .font(AppFont.body)
                .foregroundStyle(Theme.ink.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.xl)
            Spacer()
            Spacer()
        }
    }

    private var singleAmount: some View {
            VStack(spacing: Spacing.xl) {
                Spacer()
                AmountField(text: $amountText,
                            currencySymbol: Money.symbol(for: currency),
                            focused: $amountFocused)
                if kind == .income {
                    givingSplit
                }
                Spacer()
                Spacer()
            }
    }

    /// GIVE AWAY 10% ✎, tap to change the percent for this income.
    private var givePercentButton: some View {
        Button {
            givePercentText = TransactionEditor.percentString(givePercent)
            editingGivePercent = true
        } label: {
            StatBox(label: "Give away", value: percentText, tint: Theme.givingBox,
                    trailingSymbol: "pencil", height: Size.pillHeight)
                .frame(width: Size.pillWidth)
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Change how much of this income to give away")
    }

    /// What stays (e.g. "Salary") and what goes to the giving bucket, as the amount is typed.
    private var givingSplit: some View {
        HStack(spacing: Spacing.m) {
            StatBox(label: category?.name ?? "Income", value: Money.format(keepAmount, currency: currency),
                    tint: Theme.givingBox, height: Size.pillHeight)
            StatBox(label: "Give away", value: Money.format(giveAmount, currency: currency),
                    tint: Theme.givingBox, height: Size.pillHeight)
        }
        .frame(maxWidth: Size.pillWidth * 2 + Spacing.m)
        .padding(.horizontal, Spacing.screen)
    }

    private var percentText: String { "\(TransactionEditor.percentString(givePercent))%" }

    private var dateStep: some View {
        StepScreen(title: isBillSetup ? "Starting date" : "Date", progress: progress,
                   bottomAction: next, onBack: back) {
            VStack(spacing: Spacing.m) {
                Spacer()
                Card {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(Theme.slate)
                }
                .padding(.horizontal, Spacing.m)
                if isBillSetup {
                    Text("Due every month on the \(Self.ordinalDay(date))")
                        .font(AppFont.body)
                        .foregroundStyle(Theme.ink.opacity(0.7))
                }
                Spacer()
            }
        }
    }

    private var accountStep: some View {
        StepScreen(title: "Choose account", progress: progress, bottomAction: next, onBack: back) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    ForEach(AccountGroup.allCases) { group in
                        let items = activeAccounts.filter { $0.type.group == group }
                        if !items.isEmpty {
                            TileSection(title: group.title, items: items) { item in
                                Button {
                                    account = item
                                    accountIsFixed = true
                                    go(to: .summary)
                                } label: {
                                    AccountTile(account: item, isSelected: item.id == account?.id)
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

    /// Everything chosen so far; tap a part to change it.
    private var summaryStep: some View {
        StepScreen(title: nil, progress: progress,
                   bottomAction: StepAction(title: isBillSetup ? "Save bill" : "Save", tint: saveTint,
                                            font: AppFont.primaryButton,
                                            isEnabled: (amountMinor != nil || leavesPriceOpen) && account != nil,
                                            action: save),
                   onBack: back) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if case .payBill(let bill, let due) = purpose {
                        VStack(spacing: Spacing.xxs) {
                            Text(bill.displayName(in: categories))
                                .font(AppFont.title)
                            Text("Due \(due.formatted(.dateTime.day().month(.wide)))")
                                .font(AppFont.body)
                                .foregroundStyle(Theme.ink.opacity(0.6))
                        }
                    }
                    if isDividing {
                        summaryParts
                        summaryAmount
                        if kind == .income { summaryGiving }
                    } else if kind == .income && leavesPriceOpen {
                        summaryCategory
                        summaryAmount
                        summaryGiving
                    } else if kind == .income {
                        summaryAmount
                        HStack(alignment: .top, spacing: Spacing.l) {
                            VStack(spacing: Spacing.s) {
                                summaryCategory
                                Text(Money.format(keepAmount, currency: currency))
                                    .font(AppFont.value)
                                    .monospacedDigit()
                            }
                            VStack(spacing: Spacing.s) {
                                Button { go(to: .amount) } label: {
                                    StatBox(label: "Give away", value: percentText, tint: Theme.givingBox,
                                            height: Size.pillHeight)
                                        .frame(width: Size.pillWidth)
                                }
                                .buttonStyle(PressableStyle())
                                .accessibilityHint("Change how much to give away")
                                Text(Money.format(giveAmount, currency: currency))
                                    .font(AppFont.value)
                                    .monospacedDigit()
                            }
                        }
                    } else {
                        summaryCategory
                        summaryAmount
                    }
                    summaryDate
                    summaryAccount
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
            }
        }
    }

    /// A divided purchase: each category with its part, three to a row. Tap to change.
    private var summaryParts: some View {
        let parts = leavesPriceOpen ? chosen.map { (category: Optional($0), amountMinor: 0) } : split.parts
        let rows = stride(from: 0, to: parts.count, by: 3).map { Array(parts[$0..<min($0 + 3, parts.count)]) }
        return Button { go(to: .category) } label: {
            VStack(spacing: Spacing.m) {
                ForEach(rows.indices, id: \.self) { row in
                    HStack(alignment: .top, spacing: Spacing.m) {
                        ForEach(rows[row].indices, id: \.self) { index in
                            let part = rows[row][index]
                            VStack(spacing: Spacing.xs) {
                                CircleTile(symbol: part.category?.symbol ?? "questionmark",
                                           title: part.category?.name ?? "Uncategorized",
                                           colorHex: part.category?.colorHex ?? Theme.beigeHex)
                                    .frame(width: 92)
                                if !leavesPriceOpen {
                                    Text(Money.format(part.amountMinor, currency: currency, decimals: true))
                                        .font(AppFont.body)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                            }
                            .frame(width: 100)
                        }
                    }
                }
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Change categories")
    }

    /// Income divided across categories: the give-away share under the total.
    private var summaryGiving: some View {
        Button { go(to: .amount) } label: {
            StatBox(label: "Give away \(percentText)",
                    value: leavesPriceOpen ? "Each month" : Money.format(giveAmount, currency: currency),
                    tint: Theme.givingBox, height: Size.pillHeight)
                .frame(width: Size.pillWidth * 1.4)
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Change how much to give away")
    }

    private var summaryCategory: some View {
        Button { go(to: .category) } label: {
            CircleTile(symbol: category?.symbol ?? "questionmark",
                       title: category?.name ?? "Uncategorized",
                       colorHex: category?.colorHex ?? Theme.beigeHex)
                .frame(width: Size.circleTile)
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Change category")
    }

    private var summaryAmount: some View {
        Button { go(to: .amount) } label: {
            Text(leavesPriceOpen ? "Price varies" : Money.format(amountMinor ?? 0, currency: currency, decimals: true))
                .font(leavesPriceOpen ? AppFont.stepTitle : AppFont.display)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .accessibilityHint("Change amount")
    }

    /// "Add a description" box, e.g. "Birthday present for Anna". Grows to a few lines.
    private var noteField: some View {
        TextField(isBillSetup ? "Add a description, e.g. \(kind == .income ? "Salary" : "Netflix")" : "Add a description",
                  text: $note, axis: .vertical)
            .font(AppFont.body)
            .lineLimit(1...4)
            .focused($noteFocused)
            .submitLabel(.done)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .frame(minHeight: 48)
            .background(.white, in: RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous)
                    .strokeBorder(Theme.ink.opacity(noteFocused ? 0.8 : 0.12), lineWidth: noteFocused ? 1.5 : 1)
            }
            .padding(.horizontal, Spacing.screen)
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
        Button { go(to: .date) } label: {
            if isBillSetup {
                VStack(spacing: Spacing.xxs) {
                    Text("Every month on the \(Self.ordinalDay(date))")
                        .font(AppFont.title)
                    Text("Starting \(date.formatted(.dateTime.day().month(.wide).year()))")
                        .font(AppFont.body)
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
            } else {
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                    .font(AppFont.title)
            }
        }
        .accessibilityHint(isBillSetup ? "Change starting date" : "Change date")
    }

    /// "1st", "14th", "22nd": the day of the month of `date`.
    static func ordinalDay(_ date: Date) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en")
        formatter.numberStyle = .ordinal
        let day = Calendar.current.component(.day, from: date)
        return formatter.string(from: day as NSNumber) ?? "\(day)"
    }

    @ViewBuilder
    private var summaryAccount: some View {
        if let account {
            VStack(spacing: Spacing.xs) {
                SectionHeader(text: account.type.group.title)
                Button { go(to: .account) } label: {
                    AccountTile(account: account)
                        .frame(width: 120)
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint("Change account")
            }
        }
    }

    // MARK: Navigation

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height), abs(dx) > 60 else { return }
                if dx < 0 {
                    if canGoForward { forward() }
                } else {
                    back()
                }
            }
    }

    private func go(to next: Step) {
        amountFocused = false
        withAnimation(.easeInOut(duration: 0.3)) {
            movingForward = next > step
            step = next
        }
    }

    private func forward() {
        guard canGoForward, let next = Step(rawValue: step.rawValue + 1) else { return }
        go(to: next)
    }

    private func back() {
        if step == .category, openedParent != nil {
            withAnimation { openedParent = nil }
            return
        }
        guard step != firstStep, let previous = Step(rawValue: step.rawValue - 1) else {
            dismiss()
            return
        }
        go(to: previous)
    }

    private func choose(_ newKind: CategoryKind) {
        if newKind != kind {
            chosen = []           // a category only fits one kind
            partTexts = [:]
            openedParent = nil
        }
        kind = newKind
        hasChosenKind = true
        if !accountIsFixed { account = startAccount(for: newKind) }
        go(to: .category)
    }

    /// The account used for the last expense / income, else the everyday account.
    private func startAccount(for kind: CategoryKind) -> Account? {
        if let id = Preferences.lastAccountID(for: kind),
           let remembered = activeAccounts.first(where: { $0.id == id }) {
            return remembered
        }
        return activeAccounts.first { $0.type == .checking } ?? activeAccounts.first
    }

    /// The circles to outline: the chosen categories, or their parents for sub-categories
    /// when only the top level is shown.
    private func selectedCategoryIDs(among shown: [MoneyCategory]) -> Set<UUID> {
        Set(chosen.compactMap { category in
            shown.contains(where: { $0.id == category.id }) ? category.id : category.parent?.id
        })
    }

    /// Tapping a category picks it, or un-picks it when it was already picked.
    private func toggle(_ category: MoneyCategory) {
        if let index = chosen.firstIndex(where: { $0.id == category.id }) {
            chosen.remove(at: index)
            partTexts[category.id] = nil
        } else {
            chosen.append(category)
        }
    }

    private func sortedChildren(of parent: MoneyCategory) -> [MoneyCategory] {
        categories.filter { $0.parent?.id == parent.id && !$0.isArchived }
    }

    private func save() {
        switch purpose {
        case .transaction: saveTransaction(paying: nil, due: nil)
        case .payBill(let bill, let due): saveTransaction(paying: bill, due: due)
        case .newBill:
            let bill = RecurringBill(name: "", kind: .expense, amountMinor: nil, startDate: date)
            context.insert(bill)
            saveBill(bill)
        case .editBill(let bill): saveBill(bill)
        }
    }

    private func saveBill(_ bill: RecurringBill) {
        guard let account else { return }
        let total = leavesPriceOpen ? nil : amountMinor
        if total == nil && !leavesPriceOpen { return }
        bill.name = ""   // the description is the title now
        bill.kind = kind == .income ? .income : .expense
        bill.amountMinor = total
        bill.startDate = Calendar.current.startOfDay(for: date)
        bill.accountID = account.id
        if isDividing && !leavesPriceOpen {
            bill.parts = split.parts.compactMap { part in
                part.category.map { RecurringBill.Part(categoryID: $0.id, amountMinor: part.amountMinor) }
            }
        } else {
            bill.parts = chosen.map { RecurringBill.Part(categoryID: $0.id, amountMinor: total ?? 0) }
        }
        bill.givePercent = kind == .income ? givePercent : 0
        bill.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        try? context.save()
        dismiss()
    }

    private func saveTransaction(paying bill: RecurringBill?, due: Date?) {
        guard let amountMinor, let account else { return }
        let t = MoneyTransaction(date: date, amountMinor: amountMinor, kind: kind == .income ? .income : .expense)
        context.insert(t)
        t.account = account
        if isDividing {
            t.setCategoryParts(split.parts, in: context)
        } else {
            t.category = chosen.first
        }
        t.givePercent = kind == .income ? givePercent : 0
        t.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bill, let due {
            t.billID = bill.id
            t.billDueDate = Calendar.current.startOfDay(for: due)
        } else {
            Preferences.rememberAccount(account, for: kind)
        }
        try? context.save()
        dismiss()
    }
}

#Preview {
    AddTransactionFlow()
        .modelContainer(Persistence.preview)
}
