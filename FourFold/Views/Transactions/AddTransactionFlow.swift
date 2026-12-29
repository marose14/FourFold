import SwiftUI
import SwiftData

/// Adding an expense, income or transfer one step at a time:
/// expense or income → categories → amount → date → account → summary → save.
/// A transfer has no categories: transfer → amount → date → from account → to account → summary → save.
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
/// A bill can also be a transfer (e.g. monthly saving), with the same steps as a transfer made once.
///
/// An expense can have a receipt: SCAN RECEIPT on the first step (or the icon at the top of the next ones)
/// takes a picture or a file (or one shared from another app opens the flow), fills in the shop, amount, date and category from it, and goes on to the first
/// step that still needs an answer, or the summary. A receipt added on the summary is only kept with the expense.
/// When its items belong in different categories the purchase is divided by them; CHECK THE ITEMS on the summary
/// shows which went where (see `ReceiptItemsView`).
///
/// This file has the answers so far and the frame around the pages. The rest is in files of its own:
/// `+Steps` (the pages), `+Summary` (the last page), `+Navigation` (from step to step), `+Receipt` and `+Saving`.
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

    @Environment(\.modelContext) var context
    @Environment(\.dismiss) var dismiss

    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.name)])
    private var accounts: [Account]
    @SortedCategories() var categories: [MoneyCategory]

    /// The step the flow opened on. Expense or income can only be changed when the flow began by asking.
    private let firstStep: Step
    let purpose: Purpose
    /// Whether the next transaction starts on the date of this one. Not when the date was filled in.
    var remembersDate = true

    /// The page shown. While swiping it changes halfway, see `settledStep`.
    @State var step: Step
    /// The page the flow last came to rest on.
    @State var settledStep: Step
    /// Set while one thing is changed from the summary: what it was before. DONE leads straight back to the summary.
    @State var before: Answers?
    @State var kind: CategoryKind
    /// False until expense or income has been picked, so NEXT/swipe waits for a choice.
    @State var hasChosenKind: Bool
    /// The chosen categories, in the order they were tapped.
    @State var chosen: [MoneyCategory]
    /// When a category with sub-categories is tapped, its sub-categories are shown.
    @State var openedParent: MoneyCategory?
    /// The amount, or the receipt total when the purchase is divided across categories.
    @State var amountText = ""
    /// Each chosen category's part of a divided purchase, as typed ("25 + 12").
    @State var partTexts: [UUID: String] = [:]
    /// The part of an expense you get back, e.g. what a friend owes you for dinner (see `Owed`).
    @State var owed = OwedChoice()
    /// The calculator is open on that part.
    @State var owedFocused = false
    /// The calculator leaves little room on the price page (on a small phone).
    @State var amountPageIsTight = false
    /// Bills start today; other transactions on the date of the last one.
    @State var date = Date.now
    @State var account: Account?
    /// Transfers: money moves from `account` to `toAccount`, and no categories are used.
    @State var isTransfer = false
    @State var toAccount: Account?
    /// True when the account came from the caller or was picked here, so it is not replaced
    /// by the remembered account when switching between expense and income.
    @State var accountIsFixed: Bool
    /// Incomes: the share to give when it was typed here or comes from the bill. Otherwise the category decides.
    @State var chosenGivePercent: Double?
    @State var editingGivePercent = false
    /// The accounts are open over the summary, to change it for an expense.
    @State var choosingAccount = false
    @State var givePercentText = ""
    @State var addingCategory: NewCategoryRequest?
    /// The calculator is open on the amount.
    @State var amountFocused = false
    /// Optional description, typed on the summary page (stored as the transaction's note).
    @State var note = ""
    @FocusState var noteFocused: Bool
    /// Recurring bills: whether the price changes from month to month.
    /// (A bill's title is its description, e.g. "Netflix".)
    @State var priceVaries = false
    /// Recurring bills: how often it comes, counted from `date`.
    @State var frequency = BillFrequency.monthly
    @State var customizingFrequency = false
    /// The transaction being edited, as it was when it was opened.
    @State var original: Original?
    @State var confirmsDelete = false
    /// Chosen in the menu: how to add a receipt, and the box for who was paid.
    @State var receiptWay: ReceiptWay?
    @State var addsPayee = false
    /// `TransactionEditor` is open over the summary, and what to do when it has closed.
    @State var showsAllDetails = false
    @State var afterDetails = AfterDetails.stay
    @State var gettingPaidBack = false
    /// Bills are filled in once the categories and accounts have loaded.
    @State var didPrefill = false
    @State var receipt: ReceiptFile?
    @State var receiptScanner = ReceiptScanner()
    /// Who was paid. Read from the receipt, and can be changed on the summary.
    @State var payee = ""
    @FocusState var payeeFocused: Bool
    /// The amount came from the receipt, so the summary asks to check it.
    @State var filledInFromReceipt = false
    /// The items on the receipt and the category each one is in. Empty when none were read.
    @State var items: [PlacedItem] = []
    /// The categories and amounts come from `items`, and have not been changed by hand since.
    @State var followsItems = false
    /// The item list, when it is open.
    @State var itemList: ItemList?
    /// You chose to type what each category gets, instead of sorting the items.
    @State var typesAmounts = false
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

    /// A new income that is already filled in, e.g. a month's pay from the work time page. It opens on the summary,
    /// or on the categories when there is one to choose first.
    init(incomeMinor: Int, date: Date, category: MoneyCategory?) {
        self.init(kind: .income, presetCategory: category)
        if let category, !category.hasSubcategories {
            _step = State(initialValue: .summary)
            _settledStep = State(initialValue: .summary)
        }
        _amountText = State(initialValue: Money.editableString(incomeMinor))
        _date = State(initialValue: date)
        remembersDate = false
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
    var isBillSetup: Bool {
        switch purpose {
        case .newBill, .editBill: return true
        default: return false
        }
    }

    /// An ordinary new expense, income or transfer (not a bill).
    var isTransaction: Bool {
        if case .transaction = purpose { return true }
        return false
    }

    /// A saved transaction is open.
    var isEditing: Bool {
        if case .edit = purpose { return true }
        return false
    }

    /// Receipts belong to expenses that have been paid. (One that a saved transaction already has is always shown.)
    var canHaveReceipt: Bool {
        (!isBillSetup && !isTransfer && kind == .expense) || original?.receiptID != nil
    }

    /// The price is left open: a bill whose price varies (being set up).
    var leavesPriceOpen: Bool { isBillSetup && priceVaries }

    // MARK: Derived values

    /// SAVE button colour: pink for expenses, beige for income (as in Figma).
    private var saveTint: Color { kind == .income || isTransfer ? Theme.beige : Theme.liabilityTile }

    /// Incomes: the share set aside for giving, in percent.
    var givePercent: Double { chosenGivePercent ?? Preferences.givePercent(for: chosen) }
    var giveAmount: Int { Giving.share(of: amountMinor ?? 0, percent: givePercent) }
    var keepAmount: Int { (amountMinor ?? 0) - giveAmount }

    /// The one category, when only one is chosen.
    var category: MoneyCategory? { chosen.count == 1 ? chosen.first : nil }

    /// True when the purchase is divided across several categories.
    var isDividing: Bool { chosen.count > 1 }

    var split: SplitAmounts {
        SplitAmounts(categories: chosen, totalText: amountText, partTexts: partTexts, allowsNegative: allowsNegative,
                     owed: usesOwed ? (owedAccount?.name ?? "", owed.text) : nil)
    }

    /// The accounts for money others owe you, in the currency the expense is paid in.
    var owedAccounts: [Account] {
        activeAccounts.filter {
            ($0.isOwedToMe || $0.id == original?.owedAccountID) && $0.id != account?.id
                && Money.code(for: $0.currencyCode) == Money.code(for: currency)
        }
    }

    var owedAccount: Account? { owed.account(among: owedAccounts) }

    /// Only for an expense that is paid, not a bill, and not for money back.
    var canGetBack: Bool {
        kind == .expense && !isTransfer && (isTransaction || isEditing)
            && !owedAccounts.isEmpty && (Money.parse(amountText) ?? 0) >= 0
    }

    var usesOwed: Bool { owed.isOn && canGetBack }

    /// What you get back of the expense. nil when what was typed is not a number.
    var owedMinor: Int? { usesOwed ? owed.amountMinor : 0 }

    /// You can't get back more than you paid.
    var owedIsWrong: Bool {
        guard usesOwed else { return false }
        guard let owedMinor, owedMinor >= 0 else { return true }
        return Money.parse(amountText).map { owedMinor > $0 } ?? false
    }

    /// A negative expense is money back. Not for a bill being set up, or an amount that follows a receipt's items.
    var allowsNegative: Bool { kind == .expense && !isTransfer && !isBillSetup && !editsItemsTotal }

    /// The transaction's amount (for a divided purchase: the total, once the parts add up).
    var amountMinor: Int? {
        if let original, keepsAmounts, original.amountMinor != 0 { return original.amountMinor }
        if isDividing {
            let split = split
            return split.isReady ? split.total : nil
        }
        guard let value = Money.parse(amountText), value > 0 || (allowsNegative && value < 0), !owedIsWrong else { return nil }
        return value
    }

    /// Items that must have a category before saving (unless you divide the expense by hand instead).
    var unsortedCount: Int {
        followsItems ? items.unsorted.count : 0
    }

    /// The price page changes only the total; the items decide what each category gets.
    var editsItemsTotal: Bool { followsItems && !items.isEmpty }

    var currency: String { account?.currencyCode ?? "NOK" }

    /// The accounts to choose from. A saved transaction can stay on one that is archived now.
    var activeAccounts: [Account] {
        accounts.filter { !$0.isArchived || original?.accountIDs.contains($0.id) == true }
    }

    var topCategories: [MoneyCategory] {
        categories.filter { $0.kind == kind && $0.parent == nil && isAvailable($0) }
    }

    /// Not archived, or used by the saved transaction that is open.
    func isAvailable(_ category: MoneyCategory) -> Bool {
        !category.isArchived || original?.categoryIDs.contains(category.id) == true
    }

    /// A new expense takes the account of the last one, and it is changed on the summary (see `accountSheet`).
    /// So is the account of a saved expense or income.
    var skipsAccount: Bool {
        !isTransfer && ((isTransaction && kind == .expense) || isEditing) && !activeAccounts.isEmpty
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
    var steps: [Step] {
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
        case .amount:
            return amountMinor != nil || leavesPriceOpen
                || (editsItemsTotal && (Money.parse(amountText) ?? 0) > 0 && !owedIsWrong)
        case .date: return true
        case .account: return account != nil
        case .toAccount: return toAccount != nil && toAccount?.id != account?.id
        case .summary: return false
        }
    }

    var canGoForward: Bool { isAnswered(step) }

    /// The price page is in place, so its calculator can be open.
    var isOnAmount: Bool { step == .amount && settledStep == .amount }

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
    var isInSubcategories: Bool { step == .category && openedParent != nil }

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
            owedFocused = false
        }
        .onChange(of: categories.filter(\.hasSubcategories).map(\.id)) { old, new in
            leave(Set(new).subtracting(old))
        }
        .onChange(of: owedAccounts.isEmpty) { owedAccountsChanged() }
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
            ReceiptItemsView(items: items, categories: categories, picked: list.picked,
                             owedAccounts: canGetBack ? owedAccounts : [], owedAccount: owedAccount, currency: currency,
                             onMove: move, onTotal: setItemsTotal, onEdit: editItems, onTypeAmounts: typeAmounts)
        }
        .receiptReading(receiptScanner)
        .confirmationDialog(L("Delete this transaction?"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(L("Delete"), role: .destructive, action: deleteTransaction)
            Button(L("Cancel"), role: .cancel) {}
        }
        .sheet(isPresented: $showsAllDetails, onDismiss: detailsClosed) { allDetails }
        .sheet(isPresented: $gettingPaidBack) { paidBackPage }
        .onAppear {
            prefillFromBill()
            if account == nil { account = startAccount(for: kind) }
            if let files = sharedReceipt {
                sharedReceipt = nil
                scan(.shared(files))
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
