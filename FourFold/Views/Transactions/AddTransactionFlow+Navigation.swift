import SwiftUI
import SwiftData

/// Going from step to step, and what happens when something is chosen.
extension AddTransactionFlow {
    // MARK: Navigation

    /// The answers that can be changed from the summary.
    struct Answers {
        let chosen: [MoneyCategory]
        let partTexts: [UUID: String]
        let amountText: String
        let owed: OwedChoice
        let priceVaries: Bool
        let date: Date
        let frequency: BillFrequency
        let account: Account?
        let toAccount: Account?
        let followsItems: Bool
    }

    /// Changes one thing on the summary, and nothing else.
    func change(_ target: Step) {
        before = Answers(chosen: chosen, partTexts: partTexts, amountText: amountText, owed: owed, priceVaries: priceVaries,
                         date: date, frequency: frequency, account: account, toAccount: toAccount, followsItems: followsItems)
        go(to: target)
    }

    /// Several categories need an amount each before the summary makes sense.
    private var needsAmounts: Bool { amountMinor == nil && !leavesPriceOpen && !editsItemsTotal }

    func go(to next: Step) {
        withAnimation(.easeInOut(duration: 0.3)) { step = next }
    }

    /// The pages have come to rest, after a swipe or `go(to:)`.
    func settle(on settled: Step) {
        guard settled == step, settled != settledStep else { return }
        settledStep = settled
        if settled == .kind || settled == .summary { openedParent = nil }
        // Swiped on from the category page: the items follow, as they do with NEXT.
        if settled > .category, !followsItems { _ = sortItemsIntoChosen() }
    }

    func forward() {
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
    func back() {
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
        owed = before.owed
        priceVaries = before.priceVaries
        date = before.date
        frequency = before.frequency
        account = before.account
        toAccount = before.toAccount
        followsItems = before.followsItems
        if followsItems { typesAmounts = false }
        go(to: .summary)
    }

    func choose(_ newKind: CategoryKind) {
        before = nil   // the other steps follow again
        setKind(newKind)
        go(to: .category)
    }

    func setKind(_ newKind: CategoryKind) {
        if newKind != kind {
            chosen = []           // a category only fits one kind
            partTexts = [:]
            openedParent = nil
            owed = OwedChoice()
        }
        isTransfer = false
        toAccount = nil
        kind = newKind
        hasChosenKind = true
        if !accountIsFixed { account = startAccount(for: newKind) }
    }

    // MARK: Choices

    /// A transfer has no categories; its money leaves the everyday account by default.
    func chooseTransfer() {
        before = nil
        chosen = []
        partTexts = [:]
        openedParent = nil
        followsItems = false   // a receipt scanned before this is for an expense
        owed = OwedChoice()
        kind = .expense
        isTransfer = true
        hasChosenKind = true
        if !accountIsFixed { account = startAccount(for: .expense) }
        go(to: .amount)
    }

    /// The account used for the last expense / income, else the everyday account.
    func startAccount(for kind: CategoryKind) -> Account? {
        if let id = Preferences.lastAccountID(for: kind),
           let remembered = activeAccounts.first(where: { $0.id == id }) {
            return remembered
        }
        return activeAccounts.first { $0.type == .checking } ?? activeAccounts.first
    }

    /// The circles to outline: the chosen categories, or their parents for sub-categories
    /// when only the top level is shown.
    func selectedCategoryIDs(among shown: [MoneyCategory]) -> Set<UUID> {
        Set(chosen.compactMap { category in
            shown.contains(where: { $0.id == category.id }) ? category.id : category.parent?.id
        })
    }

    /// Tapping a category picks it, or un-picks it when it was already picked.
    func toggle(_ category: MoneyCategory) {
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
    func leave(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        chosen.removeAll { ids.contains($0.id) }
        for id in ids { partTexts[id] = nil }
        for index in items.indices {
            if let id = items[index].category?.id, ids.contains(id) { items[index].category = nil }
        }
        if followsItems { divideByItems() }
    }

    func sortedChildren(of parent: MoneyCategory) -> [MoneyCategory] {
        categories.filter { $0.parent?.id == parent.id && isAvailable($0) }
    }
}
