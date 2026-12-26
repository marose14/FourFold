import SwiftUI
import SwiftData

/// Adding an expense or income one step at a time:
/// expense or income → categories → amount → date → account → summary → save.
///
/// The steps are pages: swipe left (or NEXT) to go on once the step has a value, swipe right to go back.
/// The arrow at the top, the button and the dots stay in place. The arrow closes the flow from any step.
/// Tapping a choice (expense/income, account) also goes on straight away. Categories are
/// different: tap one or more, then NEXT. With several, the price page divides the total
/// across them (see `SplitAmountsEditor`); it is still one transaction on the account.
/// For income, part of the amount (10% by default) is set aside in the giving bucket.
/// The account remembers: a new expense or income starts on the account used for the last one.
/// An expense isn't asked about it: it goes straight from the date to the summary, where the account can be changed.
///
/// A saved transaction opens on the summary too (`Purpose.edit`, see `View.opensTransaction`). Then there are no steps
/// to go through: tapping a part opens its page, and DONE or BACK returns. The menu at the top deletes it, or opens
/// `TransactionEditor`, which also has the type and the time of day.
///
/// The same steps set up a recurring bill (`Purpose.newBill` / `.editBill`): the date is the
/// starting date and how often it comes, the price can be fixed or vary, and the summary asks for a name. Paying a bill
/// (`.payBill`) opens the flow filled in from the bill, on the summary (or on the price when it varies).
/// A bill can also be a transfer (e.g. monthly saving): it skips the categories and asks for the
/// account the money leaves (FROM) and the one it goes to (TO), as two steps.
///
/// An expense can have a receipt: SCAN RECEIPT on the first step (or the icon at the top of the next ones)
/// takes a picture or a file (or one shared from another app opens the flow), fills in the shop, amount, date and category from it, and goes on to the first
/// step that still needs an answer, or the summary. A receipt added on the summary is only kept with the expense.
/// When its items belong in different categories the purchase is divided by them; CHECK THE ITEMS on the summary
/// shows which went where (see `ReceiptItemsView`).
struct AddTransactionFlow: View {
    enum Purpose {
        case transaction
        case newBill
        case editBill(RecurringBill)
        /// Pay a bill once; `due` is the due date it is for.
        case payBill(RecurringBill, due: Date)
        /// Look at a saved transaction, and change it.
        case edit(MoneyTransaction)
    }

    enum Step: Int, Comparable, CaseIterable {
        case kind, category, amount, date, account, toAccount, summary

        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.name)])
    private var accounts: [Account]
    @SortedCategories() private var categories: [MoneyCategory]

    /// The step the flow opened on. Expense or income can only be changed when the flow began by asking.
    private let firstStep: Step
    private let purpose: Purpose

    /// The page shown. While swiping it changes halfway, see `settledStep`.
    @State private var step: Step
    /// The page the flow last came to rest on.
    @State private var settledStep: Step
    /// Set while one thing is changed from the summary: what it was before. DONE leads straight back to the summary.
    @State private var before: Answers?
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
    /// Bills start today; other transactions on the date of the last one.
    @State private var date = Date.now
    @State private var account: Account?
    /// Transfer bills: money moves from `account` to `toAccount`, and no categories are used.
    @State private var isTransfer = false
    @State private var toAccount: Account?
    /// True when the account came from the caller or was picked here, so it is not replaced
    /// by the remembered account when switching between expense and income.
    @State private var accountIsFixed: Bool
    /// Incomes: the share to give when it was typed here or comes from the bill. Otherwise the category decides.
    @State private var chosenGivePercent: Double?
    @State private var editingGivePercent = false
    /// The accounts are open over the summary, to change it for an expense.
    @State private var choosingAccount = false
    @State private var givePercentText = ""
    @State private var addingCategory: NewCategoryRequest?
    /// The calculator is open on the amount.
    @State private var amountFocused = false
    /// Optional description, typed on the summary page (stored as the transaction's note).
    @State private var note = ""
    @FocusState private var noteFocused: Bool
    /// Recurring bills: whether the price changes from month to month.
    /// (A bill's title is its description, e.g. "Netflix".)
    @State private var priceVaries = false
    /// Recurring bills: how often it comes, counted from `date`.
    @State private var frequency = BillFrequency.monthly
    @State private var customizingFrequency = false
    /// The transaction being edited, as it was when it was opened.
    @State private var original: Original?
    @State private var confirmsDelete = false
    /// Chosen in the menu: how to add a receipt, and the box for who was paid.
    @State private var receiptWay: ReceiptWay?
    @State private var addsPayee = false
    /// `TransactionEditor` is open over the summary, and what to do when it has closed.
    @State private var showsAllDetails = false
    @State private var afterDetails = AfterDetails.stay
    /// Bills are filled in once the categories and accounts have loaded.
    @State private var didPrefill = false
    @State private var receipt: ReceiptFile?
    @State private var receiptScanner = ReceiptScanner()
    /// Who was paid. Read from the receipt, and can be changed on the summary.
    @State private var payee = ""
    @FocusState private var payeeFocused: Bool
    /// The amount came from the receipt, so the summary asks to check it.
    @State private var filledInFromReceipt = false
    /// The items on the receipt and the category each one is in. Empty when none were read.
    @State private var items: [PlacedItem] = []
    /// The categories and amounts come from `items`, and have not been changed by hand since.
    @State private var followsItems = false
    /// The item list, when it is open.
    @State private var itemList: ItemList?
    /// You chose to type what each category gets, instead of sorting the items.
    @State private var typesAmounts = false
    /// A receipt from the share menu of another app, scanned as soon as the flow opens.
    @State private var sharedReceipt: [Data]?

    /// - Parameters:
    ///   - kind: skip the "expense or income" question.
    ///   - presetCategory: skip straight to the amount (e.g. "+" on the Left to give page),
    ///     or to its sub-categories when it has any.
    ///   - presetAccount: the account chosen to start with.
    init(kind: CategoryKind? = nil, presetCategory: MoneyCategory? = nil, presetAccount: Account? = nil) {
        // Which of its sub-categories is still to be chosen, if it has any.
        let opened = presetCategory.flatMap { $0.hasSubcategories ? $0 : nil }
        let ready = opened == nil ? presetCategory : nil
        let start: Step = ready != nil ? .amount : (presetCategory != nil || kind != nil ? .category : .kind)
        firstStep = start
        _step = State(initialValue: start)
        _settledStep = State(initialValue: start)
        _kind = State(initialValue: presetCategory?.kind ?? kind ?? .expense)
        _hasChosenKind = State(initialValue: presetCategory != nil || kind != nil)
        _chosen = State(initialValue: ready.map { [$0] } ?? [])
        _openedParent = State(initialValue: opened)
        _account = State(initialValue: presetAccount)
        _accountIsFixed = State(initialValue: presetAccount != nil)
        _date = State(initialValue: Preferences.startDate)
        purpose = .transaction
    }

    /// A new expense from a receipt that was shared from another app: a PDF, or a picture of each page.
    init(sharedReceipt: [Data]) {
        self.init()
        _sharedReceipt = State(initialValue: sharedReceipt)
    }

    /// Open a saved transaction.
    init(transaction: MoneyTransaction) {
        self.init(purpose: .edit(transaction))
        _kind = State(initialValue: transaction.kind == .income ? .income : .expense)
        _isTransfer = State(initialValue: transaction.kind == .transfer)
        _hasChosenKind = State(initialValue: true)
        _accountIsFixed = State(initialValue: true)
    }

    /// Set up a recurring bill, change one, or pay one month of it.
    init(purpose: Purpose) {
        self.purpose = purpose
        let start: Step
        switch purpose {
        case .transaction, .newBill: start = .kind
        case .editBill, .edit: start = .summary
        case .payBill(let bill, let due):
            // Straight to SAVE when the month's price is known (and, for a divided bill, its parts too).
            let partsKnown = bill.parts.count <= 1 || bill.plannedPrice(for: due) == nil
            start = bill.price(for: due) != nil && partsKnown ? .summary : .amount
        }
        firstStep = start
        _step = State(initialValue: start)
        _settledStep = State(initialValue: start)
        let bill: RecurringBill? = {
            switch purpose {
            case .editBill(let bill), .payBill(let bill, _): return bill
            default: return nil
            }
        }()
        _kind = State(initialValue: bill?.categoryKind ?? .expense)
        _isTransfer = State(initialValue: bill?.isTransfer ?? false)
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

    /// An ordinary new expense or income (not a bill).
    private var isTransaction: Bool {
        if case .transaction = purpose { return true }
        return false
    }

    /// A saved transaction is open.
    private var isEditing: Bool {
        if case .edit = purpose { return true }
        return false
    }

    /// Receipts belong to expenses that have been paid. (One that a saved transaction already has is always shown.)
    private var canHaveReceipt: Bool {
        (!isBillSetup && !isTransfer && kind == .expense) || original?.receiptID != nil
    }

    /// The price is left open: a bill whose price varies (being set up).
    private var leavesPriceOpen: Bool { isBillSetup && priceVaries }

    // MARK: Derived values

    /// SAVE button colour: pink for expenses, beige for income (as in Figma).
    private var saveTint: Color { kind == .income || isTransfer ? Theme.beige : Theme.liabilityTile }

    /// Incomes: the share set aside for giving, in percent.
    private var givePercent: Double { chosenGivePercent ?? Preferences.givePercent(for: chosen) }
    private var giveAmount: Int { Giving.share(of: amountMinor ?? 0, percent: givePercent) }
    private var keepAmount: Int { (amountMinor ?? 0) - giveAmount }

    /// The one category, when only one is chosen.
    private var category: MoneyCategory? { chosen.count == 1 ? chosen.first : nil }

    /// True when the purchase is divided across several categories.
    private var isDividing: Bool { chosen.count > 1 }

    private var split: SplitAmounts {
        SplitAmounts(categories: chosen, totalText: amountText, partTexts: partTexts, allowsNegative: allowsNegative)
    }

    /// A negative expense is money back. Not for a bill being set up, or an amount that follows a receipt's items.
    private var allowsNegative: Bool { kind == .expense && !isTransfer && !isBillSetup && !editsItemsTotal }

    /// The transaction's amount (for a divided purchase: the total, once the parts add up).
    private var amountMinor: Int? {
        if let original, keepsAmounts, original.amountMinor != 0 { return original.amountMinor }
        if isDividing {
            let split = split
            return split.isReady ? split.total : nil
        }
        guard let value = Money.parse(amountText), value > 0 || (allowsNegative && value < 0) else { return nil }
        return value
    }

    /// Items that must have a category before saving (unless you divide the expense by hand instead).
    private var unsortedCount: Int {
        followsItems ? items.unsorted.count : 0
    }

    /// The price page changes only the total; the items decide what each category gets.
    private var editsItemsTotal: Bool { followsItems && !items.isEmpty }

    private var currency: String { account?.currencyCode ?? "NOK" }

    /// The accounts to choose from. A saved transaction can stay on one that is archived now.
    private var activeAccounts: [Account] {
        accounts.filter { !$0.isArchived || original?.accountIDs.contains($0.id) == true }
    }

    private var topCategories: [MoneyCategory] {
        categories.filter { $0.kind == kind && $0.parent == nil && isAvailable($0) }
    }

    /// Not archived, or used by the saved transaction that is open.
    private func isAvailable(_ category: MoneyCategory) -> Bool {
        !category.isArchived || original?.categoryIDs.contains(category.id) == true
    }

    /// A new expense takes the account of the last one, and it is changed on the summary (see `accountSheet`).
    /// So is the account of a saved expense or income.
    private var skipsAccount: Bool {
        ((isTransaction && kind == .expense) || (isEditing && !isTransfer)) && !activeAccounts.isEmpty
    }

    /// The steps this flow goes through: categories for expenses and income,
    /// FROM and TO accounts instead for transfers.
    private func isUsed(_ step: Step) -> Bool {
        switch step {
        case .category: return !isTransfer
        case .account: return !skipsAccount
        case .toAccount: return isTransfer
        default: return true
        }
    }

    /// Every step of this flow, in order.
    private var steps: [Step] {
        Step.allCases.filter { isUsed($0) && ($0 != .kind || firstStep == .kind) }
    }

    /// The steps that can be opened now: up to the first one, from the page shown, that still needs an answer.
    private var openSteps: [Step] {
        let steps = steps
        let shown = steps.firstIndex(of: step) ?? 0
        let unanswered = steps.indices.first { $0 >= shown && !isAnswered(steps[$0]) } ?? steps.count - 1
        // A page on its way out stays until it is off the screen.
        let leaving = steps.firstIndex(of: settledStep) ?? 0
        return Array(steps[...max(unanswered, leaving)])
    }

    /// Whether a step has a value, so NEXT and swiping left can go on from it.
    private func isAnswered(_ step: Step) -> Bool {
        switch step {
        case .kind: return hasChosenKind
        // A saved transaction without a category can stay that way.
        case .category: return !chosen.isEmpty || original?.chosen.isEmpty == true
        case .amount: return amountMinor != nil || leavesPriceOpen || (editsItemsTotal && (Money.parse(amountText) ?? 0) > 0)
        case .date: return true
        case .account: return account != nil
        case .toAccount: return toAccount != nil && toAccount?.id != account?.id
        case .summary: return false
        }
    }

    private var canGoForward: Bool { isAnswered(step) }

    /// The price page is in place, so its calculator can be open.
    private var isOnAmount: Bool { step == .amount && settledStep == .amount }

    /// The button on the summary: SAVE, or PAY for a bill being paid (the same word as in the bills list).
    private var saveTitle: String {
        switch purpose {
        case .transaction, .edit: return L("Save")
        case .newBill, .editBill: return L("Save bill")
        case .payBill(let bill, _): return bill.payTitle
        }
    }

    /// The button at the bottom: NEXT, or SAVE/PAY on the summary.
    private var bottomAction: StepAction {
        if step == .summary {
            return StepAction(title: saveTitle, tint: saveTint,
                              font: AppFont.primaryButton, isEnabled: canSave) {
                // Not on a second tap on NEXT, while the summary is still on its way in.
                if settledStep == .summary { save() }
            }
        }
        if before != nil {
            // Changing one thing from the summary. BACK drops the change.
            return StepAction(title: L("Done"), isEnabled: canGoForward, action: forward)
        }
        return StepAction(isEnabled: canGoForward, hasArrow: true, action: forward)
    }

    private var canGoBack: Bool {
        before != nil || isInSubcategories || isEditing || step != steps.first
    }

    /// The sub-categories of one category are shown, so BACK goes to all the categories first.
    private var isInSubcategories: Bool { step == .category && openedParent != nil }

    private var canSave: Bool {
        (amountMinor != nil || leavesPriceOpen) && account != nil && unsortedCount == 0
            && (!isTransfer || (toAccount != nil && toAccount?.id != account?.id))
    }

    // MARK: Body

    var body: some View {
        let steps = steps, openSteps = openSteps
        VStack(spacing: 0) {
            StepTopBar(closes: true) { dismiss() }
                .overlay(alignment: .topTrailing) {
                    topAccessory
                        .padding(.trailing, Spacing.screen)
                }
                .zIndex(1)   // GIVE AWAY hangs a little over the page
            StepPager(pages: openSteps, current: $step, allowsSwiping: !isEditing, onSettle: settle, page: page)
            StepButtons(action: bottomAction, canGoBack: canGoBack, onBack: back)
            if isEditing {
                Color.clear.frame(height: Spacing.l)
            } else {
                PageDots(count: steps.count, openCount: openSteps.count, selection: Binding(
                    get: { steps.firstIndex(of: step) ?? 0 },
                    set: { if $0 < openSteps.count { go(to: steps[$0]) } }))
                    .padding(.bottom, Spacing.xxs)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onChange(of: step) { old, new in
            noteFocused = false
            payeeFocused = false
            if old == .amount { useTypedTotal() }
            if new == .summary { before = nil }
        }
        .onChange(of: isOnAmount, initial: true) {
            amountFocused = isOnAmount && !leavesPriceOpen && (!isDividing || editsItemsTotal)
        }
        .onChange(of: categories.filter(\.hasSubcategories).map(\.id)) { old, new in
            leave(Set(new).subtracting(old))
        }
        .sheet(item: $addingCategory) { request in
            CategoryEditor(kind: request.kind, parent: request.parent)
        }
        .sheet(isPresented: $choosingAccount) { accountSheet }
        .sheet(isPresented: $customizingFrequency) {
            CustomFrequencySheet(frequency: frequency, start: date) { frequency = $0 }
        }
        .alert(L("Give away"), isPresented: $editingGivePercent) {
            TextField(L("Percent"), text: $givePercentText)
                .keyboardType(.decimalPad)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Save")) {
                if let value = Double(givePercentText.replacingOccurrences(of: ",", with: ".")) {
                    chosenGivePercent = min(max(value, 0), 100)
                }
            }
        } message: {
            Text(L("How many percent of this income to set aside for giving."))
        }
        .sheet(item: $itemList) { list in
            ReceiptItemsView(items: items, categories: categories, picked: list.picked, currency: currency,
                             onMove: move, onTotal: setItemsTotal, onEdit: editItems, onTypeAmounts: typeAmounts)
        }
        .receiptReading(receiptScanner)
        .confirmationDialog(L("Delete this transaction?"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(L("Delete"), role: .destructive, action: deleteTransaction)
            Button(L("Cancel"), role: .cancel) {}
        }
        .sheet(isPresented: $showsAllDetails, onDismiss: detailsClosed) { allDetails }
        .onAppear {
            prefillFromBill()
            if account == nil { account = startAccount(for: kind) }
            if let files = sharedReceipt {
                sharedReceipt = nil
                scan(.shared(files))
            }
        }
    }

    // MARK: Saved transactions

    /// What a saved transaction was when it was opened. Kept apart from the transaction, which can be deleted
    /// while this page is still closing.
    private struct Original {
        let amountMinor: Int
        /// Its categories, each once.
        let chosen: [MoneyCategory]
        let partTexts: [UUID: String]
        /// The divided amount, including parts whose category was deleted.
        let parts: [(category: MoneyCategory?, amountMinor: Int)]
        /// Its categories and the ones they are in.
        let categoryIDs: Set<UUID>
        let accountIDs: Set<UUID>
        let receiptID: UUID?

        init(_ t: MoneyTransaction) {
            amountMinor = t.amountMinor
            let parts = t.kind == .transfer ? [] : t.categoryParts
            self.parts = t.isSplit ? parts.map { ($0.category, $0.amountMinor) } : []
            var chosen: [MoneyCategory] = []
            var sums: [UUID: Int] = [:]
            for part in parts {
                guard let category = part.category else { continue }
                if sums[category.id] == nil { chosen.append(category) }
                sums[category.id, default: 0] += part.amountMinor
            }
            self.chosen = chosen
            partTexts = chosen.count > 1 ? sums.mapValues { Money.editableString($0) } : [:]
            categoryIDs = Set(chosen.map(\.id) + chosen.compactMap { $0.parent?.id })
            accountIDs = Set([t.account?.id, t.toAccount?.id].compactMap { $0 })
            receiptID = t.receipt?.id
        }
    }

    private enum AfterDetails { case stay, close, delete }

    /// The amount and the categories of the saved transaction are as they were, so saving leaves them alone.
    private var keepsAmounts: Bool {
        guard let original else { return false }
        return chosen.map(\.id) == original.chosen.map(\.id)
            && Money.parse(amountText) == original.amountMinor
            && chosen.allSatisfy {
                SplitAmounts.evaluate(partTexts[$0.id] ?? "") == SplitAmounts.evaluate(original.partTexts[$0.id] ?? "")
            }
    }

    /// The parts to show as they were saved, when the category of one of them was deleted.
    private var savedParts: [(category: MoneyCategory?, amountMinor: Int)]? {
        guard let original, keepsAmounts, original.parts.contains(where: { $0.category == nil }) else { return nil }
        return original.parts
    }

    private func prefill(from t: MoneyTransaction) {
        let original = Original(t)
        self.original = original
        chosen = original.chosen
        partTexts = original.partTexts
        amountText = Money.editableString(t.amountMinor)
        date = t.date
        account = t.account
        toAccount = isTransfer ? t.toAccount : nil
        chosenGivePercent = t.givePercent
        note = t.note
        payee = t.payee
        receipt = t.receipt?.file
    }

    /// The "…" at the top right of a saved transaction.
    private var transactionMenu: some View {
        Menu {
            Button(L("Edit \(savedKind.title.lowercased())"), systemImage: "pencil") {
                noteFocused = false
                payeeFocused = false
                showsAllDetails = true
            }
            if canHaveReceipt, receipt == nil {
                Menu(L("Add receipt"), systemImage: "doc.text.viewfinder") { ReceiptWayButtons(way: $receiptWay) }
            }
            if !isTransfer, !showsPayee {
                Button(kind == .income ? L("Add payer") : L("Add payee"), systemImage: "person", action: addPayee)
            }
            Button(L("Delete transaction"), systemImage: "trash", role: .destructive) { confirmsDelete = true }
        } label: {
            ToolbarIcon(symbol: "ellipsis")
        }
        .menuOrder(.fixed)
        .accessibilityLabel(L("More"))
        .addsReceipt($receiptWay, onPick: scan)
    }

    private var savedKind: TransactionKind { isTransfer ? .transfer : kind == .income ? .income : .expense }

    /// Shows the empty box, ready to type in. It goes away again if it is left empty.
    private func addPayee() {
        withAnimation { addsPayee = true }
        // Once the box is there and the menu is gone.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { payeeFocused = true }
    }

    /// Everything on one page, with what was changed on the summary so far.
    @ViewBuilder
    private var allDetails: some View {
        if case .edit(let transaction) = purpose {
            let parts = savedParts ?? (isDividing ? split.parts : [])
            TransactionEditor(existing: transaction, draft: TransactionEditor.Draft(
                amountText: amountText, date: date, account: account, toAccount: toAccount,
                category: parts.isEmpty ? chosen.first : nil,
                parts: parts.map { EditorPart(category: $0.category, amountText: Money.editableString($0.amountMinor)) },
                payee: payee, note: note, givePercent: givePercent,
                receipt: receipt, changesReceipt: receipt?.id != original?.receiptID),
                              onSave: { afterDetails = .close }, onDelete: { afterDetails = .delete })
        }
    }

    private func detailsClosed() {
        switch afterDetails {
        case .stay: break
        case .close: dismiss()
        case .delete: deleteTransaction()
        }
    }

    private func deleteTransaction() {
        guard case .edit(let transaction) = purpose else { return }
        context.remove(transaction)
        context.saveOrWarn()
        dismiss()
    }

    private func saveChanges(to t: MoneyTransaction) {
        guard let amountMinor, let account else { return }
        if isTransfer && (toAccount == nil || toAccount?.id == account.id) { return }
        if !keepsAmounts {
            t.amountMinor = amountMinor
            if isDividing {
                t.setCategoryParts(split.parts, in: context)
            } else {
                if t.isSplit { t.setCategoryParts([], in: context) }
                t.category = isTransfer ? nil : chosen.first
            }
        }
        t.date = date
        t.account = account
        t.toAccount = isTransfer ? toAccount : nil
        t.givePercent = kind == .income && !isTransfer ? givePercent : 0
        t.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        t.payee = payee.trimmingCharacters(in: .whitespacesAndNewlines)
        if receipt?.id != original?.receiptID { t.setReceipt(receipt, in: context) }
        t.updatedAt = .now
        context.saveOrWarn()
        dismiss()
    }

    /// Fills in the steps from the bill being changed or paid, or the saved transaction.
    private func prefillFromBill() {
        guard !didPrefill else { return }
        didPrefill = true
        let bill: RecurringBill
        switch purpose {
        case .transaction, .newBill: return
        case .edit(let transaction):
            prefill(from: transaction)
            return
        case .editBill(let b):
            bill = b
            priceVaries = !b.hasFixedPrice
            date = b.startDate
            frequency = b.frequency
        case .payBill(let b, let due):
            bill = b
            // Paying early (before the due date) is dated today.
            date = min(due, Calendar.current.startOfDay(for: .now)) == due ? due : .now
        }
        kind = bill.categoryKind
        isTransfer = bill.isTransfer
        chosen = isTransfer ? [] : bill.categories(in: categories)
        account = activeAccounts.first { $0.id == bill.accountID }
        toAccount = bill.isTransfer ? activeAccounts.first { $0.id == bill.toAccountID } : nil
        chosenGivePercent = bill.givePercent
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

    /// At the right of the back arrow: the share to give away, or the scan icon.
    @ViewBuilder
    private var topAccessory: some View {
        switch step {
        case .amount where kind == .income && !isTransfer: givePercentButton
        case .category, .amount: scanButton
        case .summary where isEditing: transactionMenu
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func page(_ step: Step) -> some View {
        switch step {
        case .kind: kindStep
        case .category: categoryStep
        case .amount: amountStep
        case .date: dateStep
        case .account: accountStep
        case .toAccount: toAccountStep
        case .summary: summaryStep
        }
    }

    // MARK: Steps

    private var kindStep: some View {
        StepPage {
            VStack(spacing: isBillSetup ? Spacing.xl : Spacing.xl * 2) {
                BigButton(title: L("Expense"), tint: Theme.liabilityTile, height: Size.choiceButtonHeight,
                          isSelected: hasChosenKind && !isTransfer && kind == .expense) {
                    choose(.expense)
                }
                BigButton(title: L("Income"), tint: Theme.assetTile, height: Size.choiceButtonHeight,
                          isSelected: hasChosenKind && !isTransfer && kind == .income) {
                    choose(.income)
                }
                // Recurring transfers, e.g. a monthly saving (only bills; a one-off transfer is
                // added from the accounts page).
                if isBillSetup {
                    BigButton(title: L("Transfer"), tint: Theme.beige, height: Size.choiceButtonHeight,
                              isSelected: hasChosenKind && isTransfer) {
                        chooseTransfer()
                    }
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
    private var scanButton: some View {
        if canHaveReceipt && receipt == nil && before == nil && !isEditing {
            ReceiptPicker(onPick: scan) { ToolbarIcon(symbol: "doc.text.viewfinder") }
                .accessibilityLabel("Scan receipt")
        }
    }

    private var categoryStep: some View {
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

    private var amountStep: some View {
        // When dividing, the TOTAL row takes the title's place, leaving room for the category boxes.
        StepPage(title: isDividing && !leavesPriceOpen && !editsItemsTotal ? nil : (kind == .income || isTransfer ? L("Amount") : L("Price")),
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
                                       isOpen: isOnAmount)
                        .padding(.top, kind == .income ? Spacing.m : 0)   // below GIVE AWAY
                } else {
                    singleAmount
                }
            }
        }
        .onChange(of: amountFocused) { _, focused in
            // The calculator's own DONE is enough when only the price is being changed.
            if !focused, before != nil, step == .amount, !isBillSetup, kind == .expense { forward() }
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
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: Spacing.xs)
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
                    Spacer(minLength: Spacing.xs)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// GIVE AWAY 10% ✎, tap to change the percent for this income.
    private var givePercentButton: some View {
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
    private func givingSplit(giveLabel: String) -> some View {
        HStack(spacing: Spacing.m) {
            StatBox(label: category?.name ?? L("Income"), value: Money.format(keepAmount, currency: currency),
                    tint: Theme.givingBox, height: Size.pillHeight)
            StatBox(label: giveLabel, value: Money.format(giveAmount, currency: currency),
                    tint: Theme.givingBox, height: Size.pillHeight)
        }
        .frame(maxWidth: Size.pillWidth * 2 + Spacing.m)
        .padding(.horizontal, Spacing.screen)
    }

    private var percentText: String { "\(TransactionEditor.percentString(givePercent))%" }

    private var dateStep: some View {
        StepPage(title: isBillSetup ? L("Starting date") : L("Date")) {
            VStack(spacing: Spacing.m) {
                Spacer()
                Card {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(Theme.slate)
                }
                .padding(.horizontal, Spacing.m)
                if isBillSetup {
                    FrequencyPicker(frequency: $frequency, start: date) { customizingFrequency = true }
                        .padding(.horizontal, Spacing.screen)
                }
                Spacer()
            }
        }
    }

    private var accountStep: some View {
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
    private var accountSheet: some View {
        VStack(spacing: 0) {
            StepTopBar(closes: true) { choosingAccount = false }
            StepPage(title: L("Choose account")) {
                accountGrid(selected: account?.id) { item in
                    account = item
                    accountIsFixed = true
                    choosingAccount = false
                }
            }
        }
        .padding(.top, Spacing.s)
        .background(Theme.background.ignoresSafeArea())
    }

    /// Transfers: where the money goes. The FROM account can't be picked again.
    private var toAccountStep: some View {
        StepPage(title: L("To account")) {
            accountGrid(selected: toAccount?.id, excluding: account?.id) { item in
                toAccount = item
                go(to: .summary)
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

    /// Everything chosen so far; tap a part to change it.
    private var summaryStep: some View {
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
                    summaryArrow()
                    summaryAccount
                }
            } else {
                if account != nil {
                    summaryAccount
                    // Money back goes the other way.
                    summaryArrow(pointsLeft: (amountMinor ?? 0) < 0)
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

    private func summaryArrow(pointsLeft: Bool = false) -> some View {
        Image(systemName: pointsLeft ? "arrow.left" : "arrow.right")
            .font(AppFont.icon(22, weight: .regular))
            .foregroundStyle(Theme.slate)
            .accessibilityHidden(true)
    }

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
            Text(leavesPriceOpen ? L("Price varies") : Money.format(amountMinor ?? Money.parse(amountText) ?? 0, currency: currency, decimals: true))
                .font(leavesPriceOpen ? AppFont.stepTitle : AppFont.display)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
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
                    Button { itemList = ItemList() } label: { receiptPill(unsortedCount > 0 ? L("Sort the items") : L("Check the items"), symbol: "list.bullet") }
                        .buttonStyle(PressableStyle())
                }
            }
        } else if !isEditing {   // else it is in the menu
            ReceiptPicker(onPick: scan) {
                receiptPill(L("Add receipt"), symbol: "doc.text.viewfinder")
            }
        }
    }

    /// Who was paid (or who paid you), when there is something to show, to keep the page short.
    /// It is added from the menu of a saved transaction, or comes with the receipt of a new one.
    private var showsPayee: Bool {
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

    private func receiptPill(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(AppFont.body)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: Size.tapTarget)
            .background(Theme.beige, in: Capsule())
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
            summaryArrow()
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

    // MARK: Navigation

    private struct ItemList: Identifiable {
        let id = UUID()
        /// The categories just picked for the items, shown even before there is anything in them.
        var picked: [MoneyCategory] = []
    }

    /// The answers that can be changed from the summary.
    private struct Answers {
        let chosen: [MoneyCategory]
        let partTexts: [UUID: String]
        let amountText: String
        let priceVaries: Bool
        let date: Date
        let frequency: BillFrequency
        let account: Account?
        let toAccount: Account?
        let followsItems: Bool
    }

    /// Changes one thing on the summary, and nothing else.
    private func change(_ target: Step) {
        before = Answers(chosen: chosen, partTexts: partTexts, amountText: amountText, priceVaries: priceVaries,
                         date: date, frequency: frequency, account: account, toAccount: toAccount, followsItems: followsItems)
        go(to: target)
    }

    /// Several categories need an amount each before the summary makes sense.
    private var needsAmounts: Bool { amountMinor == nil && !leavesPriceOpen && !editsItemsTotal }

    private func go(to next: Step) {
        withAnimation(.easeInOut(duration: 0.3)) { step = next }
    }

    /// The pages have come to rest, after a swipe or `go(to:)`.
    private func settle(on settled: Step) {
        guard settled == step, settled != settledStep else { return }
        settledStep = settled
        if settled == .kind || settled == .summary { openedParent = nil }
        // Swiped on from the category page: the items follow, as they do with NEXT.
        if settled > .category, !followsItems { _ = sortItemsIntoChosen() }
    }

    private func forward() {
        guard canGoForward else { return }
        if step == .category, sortItemsIntoChosen() { return }
        if before != nil {
            go(to: needsAmounts ? .amount : .summary)
            return
        }
        guard let index = steps.firstIndex(of: step), index + 1 < steps.count else { return }
        go(to: steps[index + 1])
    }

    /// One step back: out of the sub-categories, back to the summary when changing something from there,
    /// or else to the step before.
    private func back() {
        if isInSubcategories {
            withAnimation { openedParent = nil }
        } else if before != nil {
            cancelChange()
        } else if isEditing {
            dismiss()
        } else if let index = steps.firstIndex(of: step), index > 0 {
            go(to: steps[index - 1])
        }
    }

    /// Back to the summary as it was before the change.
    private func cancelChange() {
        guard let before else { return }
        chosen = before.chosen
        partTexts = before.partTexts
        amountText = before.amountText
        priceVaries = before.priceVaries
        date = before.date
        frequency = before.frequency
        account = before.account
        toAccount = before.toAccount
        followsItems = before.followsItems
        if followsItems { typesAmounts = false }
        go(to: .summary)
    }

    private func choose(_ newKind: CategoryKind) {
        before = nil   // the other steps follow again
        setKind(newKind)
        go(to: .category)
    }

    private func setKind(_ newKind: CategoryKind) {
        if newKind != kind {
            chosen = []           // a category only fits one kind
            partTexts = [:]
            openedParent = nil
        }
        isTransfer = false
        toAccount = nil
        kind = newKind
        hasChosenKind = true
        if !accountIsFixed { account = startAccount(for: newKind) }
    }

    // MARK: Receipt

    private func scan(_ source: ReceiptSource) {
        // Categories you have chosen yourself are kept, but one can still be divided by the items.
        let sorting: ReceiptItemSorting
        if step == .kind || (chosen.isEmpty && !isTransfer) {
            sorting = .sort
        } else if isTransaction, let category {
            sorting = .keepTogether(in: category)
        } else {
            sorting = .ignore
        }
        var hasBlanks = step != .summary || ((isTransaction || isEditing) && payee.isEmpty)
        if case .keepTogether = sorting { hasBlanks = true }
        receiptScanner.read(source, fillsIn: hasBlanks, items: sorting, categories: categories, in: context, onAttach: { file in
            receipt = file
            filledInFromReceipt = false
            items = []
            followsItems = false
            guard step == .kind else { return }
            // Starting (over) from a receipt: it decides everything.
            setKind(.expense)
            chosen = []
            partTexts = [:]
            openedParent = nil
            amountText = ""
            payee = ""
            date = Preferences.startDate
        }, onRead: fillIn)
    }

    /// Uses what was read from the receipt. On the summary everything is already filled in, so only the shop is added.
    private func fillIn(from info: ReceiptInfo, suggested: MoneyCategory?, listed: [PlacedItem]) {
        if isTransaction || isEditing, payee.isEmpty, let merchant = info.merchant { payee = merchant }
        guard step != .summary, !isEditing else {
            // The items are only of use when they are for the amount that was typed.
            if info.foreignCurrency == nil, !listed.isEmpty, listed.totalMinor == amountMinor {
                items = listed
                divideByItems()
            }
            return
        }

        if isTransaction, let day = info.date {
            // That day, at the time it is now (like picking a day in the calendar).
            let time = Calendar.current.dateComponents([.hour, .minute, .second], from: .now)
            date = Calendar.current.date(byAdding: time, to: day) ?? day
        }
        if chosen.isEmpty, let suggested { chosen = [suggested] }
        // Without a total, the items added up.
        if let total = info.totalMinor ?? (listed.isEmpty ? nil : listed.totalMinor) {
            if let foreign = info.foreignCurrency, foreign != currency {
                receiptScanner.message = L("The receipt is in \(foreign) (\(Money.format(total, currency: foreign, decimals: true))). Type in what it cost in \(currency).")
            } else {
                amountText = Money.editableString(total)
                filledInFromReceipt = true
                items = listed
                if !items.isEmpty { divideByItems() }
                if info.totalMinor == nil {
                    receiptScanner.message = L("The total could not be read. The amount is the items added up, so check it.")
                }
            }
        }
        if unsortedCount > 0 {
            go(to: .summary)
            // Straight to the list, unless there is a message to read first.
            if receiptScanner.message == nil { itemList = ItemList() }
            return
        }
        go(to: chosen.isEmpty ? .category : (amountMinor == nil ? .amount : .summary))
    }

    /// One category per kind of item, each with what its items come to.
    private func divideByItems() {
        let parts = items.parts
        chosen = parts.map(\.category)
        amountText = Money.editableString(items.totalMinor)
        followsItems = true
        typesAmounts = false
        partTexts = parts.count < 2 ? [:] : Dictionary(uniqueKeysWithValues: parts.map {
            ($0.category.id, Money.editableString($0.amountMinor))
        })
    }

    /// Leaving the category page with items from a receipt: they go in the categories chosen there. The list opens
    /// when some of them have to be moved. False when the page goes on as usual.
    private func sortItemsIntoChosen() -> Bool {
        guard !items.isEmpty, !typesAmounts, kind == .expense, !isTransfer else { return false }
        let picked = chosen
        let current = before?.chosen ?? items.compactMap(\.category)
        if Set(picked.map(\.id)) == Set(current.map(\.id)) {
            divideByItems()
            return false
        }
        items.keep(in: picked)
        divideByItems()
        go(to: .summary)
        let empty = picked.filter { category in !items.contains { $0.category?.id == category.id } }
        if !items.unsorted.isEmpty || !empty.isEmpty {
            // The new ones on top, where there is something to do.
            itemList = ItemList(picked: empty + picked.filter { category in !empty.contains { $0.id == category.id } })
        }
        return true
    }

    /// From the item list: type what each category gets, starting with what its items come to.
    private func typeAmounts(for categories: [MoneyCategory]) {
        change(.amount)
        chosen = categories
        followsItems = false
        typesAmounts = true
    }

    private func setItemsTotal(_ total: Int) {
        items.setTotal(total)
        divideByItems()
    }

    private func editItems(_ change: (inout [PlacedItem]) -> Void) {
        items.edit(change)
        divideByItems()
    }

    /// Leaving the price page: the items follow the total that was typed there.
    private func useTypedTotal() {
        guard !items.isEmpty else { return }
        let typed = amountMinor ?? Money.parse(amountText) ?? 0
        if typed > 0, typed != items.totalMinor { items.setTotal(typed) }
        if followsItems { divideByItems() }
    }

    private func move(_ moved: [PlacedItem], to category: MoneyCategory) {
        let ids = Set(moved.map(\.id))
        for index in items.indices where ids.contains(items[index].id) {
            items[index].category = category
            items[index].isMoved = true
        }
        divideByItems()
    }

    /// A transfer has no categories; its money leaves the everyday account by default.
    private func chooseTransfer() {
        before = nil
        chosen = []
        partTexts = [:]
        openedParent = nil
        kind = .expense
        isTransfer = true
        hasChosenKind = true
        if !accountIsFixed { account = startAccount(for: .expense) }
        go(to: .amount)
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
        followsItems = false
        if let index = chosen.firstIndex(where: { $0.id == category.id }) {
            chosen.remove(at: index)
            partTexts[category.id] = nil
        } else if let parent = category.parent, let index = chosen.firstIndex(where: { $0.id == parent.id }) {
            // A bill from before the sub-categories were made: this one takes over from the parent.
            chosen[index] = category
            partTexts[category.id] = partTexts.removeValue(forKey: parent.id)
        } else if chosen.count == 1, chosen[0].hasSubcategories {
            // The same, but for one in another category. The old one can't be un-picked, so it gives way.
            chosen = [category]
        } else {
            chosen.append(category)
        }
    }

    /// These categories just got their first sub-category, so what was going there has to be placed again.
    private func leave(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        chosen.removeAll { ids.contains($0.id) }
        for id in ids { partTexts[id] = nil }
        for index in items.indices {
            if let id = items[index].category?.id, ids.contains(id) { items[index].category = nil }
        }
        if followsItems { divideByItems() }
    }

    private func sortedChildren(of parent: MoneyCategory) -> [MoneyCategory] {
        categories.filter { $0.parent?.id == parent.id && isAvailable($0) }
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
        case .edit(let transaction): saveChanges(to: transaction)
        }
    }

    private func saveBill(_ bill: RecurringBill) {
        guard let account else { return }
        let total = leavesPriceOpen ? nil : amountMinor
        if total == nil && !leavesPriceOpen { return }
        if isTransfer && (toAccount == nil || toAccount?.id == account.id) { return }
        bill.name = ""   // the description is the title now
        bill.kind = isTransfer ? .transfer : (kind == .income ? .income : .expense)
        bill.amountMinor = total
        bill.setSchedule(start: date, frequency: frequency)
        bill.accountID = account.id
        bill.toAccountID = isTransfer ? toAccount?.id : nil
        if isTransfer {
            bill.parts = []
        } else if isDividing && !leavesPriceOpen {
            bill.parts = split.parts.compactMap { part in
                part.category.map { RecurringBill.Part(categoryID: $0.id, amountMinor: part.amountMinor) }
            }
        } else {
            bill.parts = chosen.map { RecurringBill.Part(categoryID: $0.id, amountMinor: total ?? 0) }
        }
        bill.givePercent = kind == .income && !isTransfer ? givePercent : 0
        bill.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        context.saveOrWarn()
        dismiss()
    }

    private func saveTransaction(paying bill: RecurringBill?, due: Date?) {
        guard let amountMinor, let account else { return }
        if isTransfer && (toAccount == nil || toAccount?.id == account.id) { return }
        let t = MoneyTransaction(date: date, amountMinor: amountMinor,
                                 kind: isTransfer ? .transfer : (kind == .income ? .income : .expense))
        context.insert(t)
        t.account = account
        if isTransfer {
            t.toAccount = toAccount
        } else if isDividing {
            t.setCategoryParts(split.parts, in: context)
        } else {
            t.category = chosen.first
        }
        t.givePercent = kind == .income && !isTransfer ? givePercent : 0
        t.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if canHaveReceipt {
            t.payee = payee.trimmingCharacters(in: .whitespacesAndNewlines)
            t.setReceipt(receipt, in: context)
            Preferences.rememberMovedItems(items)
        }
        if let bill, let due {
            t.billID = bill.id
            t.billDueDate = Calendar.current.startOfDay(for: due)
        } else {
            Preferences.rememberAccount(account, for: kind)
            Preferences.rememberDate(date)
        }
        context.saveOrWarn()
        dismiss()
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

#Preview {
    AddTransactionFlow()
        .modelContainer(Persistence.preview)
}

extension View {
    /// Opens a saved transaction on the summary page.
    func opensTransaction(_ transaction: Binding<MoneyTransaction?>) -> some View {
        fullScreenCover(item: transaction) { AddTransactionFlow(transaction: $0) }
    }
}
