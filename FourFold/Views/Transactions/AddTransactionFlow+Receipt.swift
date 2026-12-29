import SwiftUI
import SwiftData

/// Filling in the expense from a receipt, and dividing it by the items on it.
extension AddTransactionFlow {
    // MARK: Receipt

    struct ItemList: Identifiable {
        let id = UUID()
        /// The categories just picked for the items, shown even before there is anything in them.
        var picked: [MoneyCategory] = []
    }

    func scan(_ source: ReceiptSource) {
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
            owed = OwedChoice()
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

    /// One category per kind of item, each with what its items come to, and the items you get back in the account
    /// for that. When only an amount to get back was typed, each category pays its share of it.
    func divideByItems() {
        let parts = items.parts
        chosen = items.categories
        if items.hasOwed {
            owed = OwedChoice(isOn: true, text: Money.editableString(items.owedMinor), account: owed.account)
        }
        amountText = Money.editableString(items.totalMinor)
        followsItems = true
        typesAmounts = false
        let amounts = parts.map(\.amountMinor)
        let back = items.hasOwed || owedIsWrong ? 0 : owedMinor ?? 0   // the items' own are not in `parts`
        let own = back == 0 ? amounts : Money.divide(max(amounts.reduce(0, +) - back, 0), like: amounts)
        partTexts = parts.count < 2 ? [:] : Dictionary(uniqueKeysWithValues: zip(parts, own).map {
            ($0.category.id, Money.editableString($1))
        })
    }

    /// Leaving the category page with items from a receipt: they go in the categories chosen there. The list opens
    /// when some of them have to be moved. False when the page goes on as usual.
    func sortItemsIntoChosen() -> Bool {
        guard !items.isEmpty, !typesAmounts, kind == .expense, !isTransfer else { return false }
        let picked = chosen
        let current = before?.chosen ?? items.categories
        if Set(picked.map(\.id)) == Set(current.map(\.id)) {
            divideByItems()
            return false
        }
        items.keep(in: picked)
        divideByItems()
        go(to: .summary)
        let used = Set(items.filter { !$0.isOwed }.compactMap(\.category?.id) + items.categories.map(\.id))
        let empty = picked.filter { !used.contains($0.id) }
        if !items.unsorted.isEmpty || !empty.isEmpty {
            // The new ones on top, where there is something to do.
            itemList = ItemList(picked: empty + picked.filter { category in !empty.contains { $0.id == category.id } })
        }
        return true
    }

    /// From the item list: type what each category gets, starting with what its items come to.
    func typeAmounts(for categories: [MoneyCategory]) {
        change(.amount)
        // A single category had the whole amount, so it has no box of its own yet.
        if chosen.count == 1, let only = category, let amountMinor {
            partTexts[only.id] = Money.editableString(amountMinor - (owedMinor ?? 0))
        }
        chosen = categories
        followsItems = false
        typesAmounts = true
    }

    func setItemsTotal(_ total: Int) { changeItems { $0.setTotal(total) } }

    func editItems(_ change: (inout [PlacedItem]) -> Void) { changeItems { $0.edit(change) } }

    private func changeItems(_ change: (inout [PlacedItem]) -> Void) {
        let hadOwed = items.hasOwed
        change(&items)
        // The last one you got back was moved away.
        if hadOwed, !items.hasOwed { owed = OwedChoice(account: owed.account) }
        divideByItems()
    }

    /// Leaving the price page: the items follow the total that was typed there.
    func useTypedTotal() {
        guard !items.isEmpty, !isTransfer else { return }
        let typed = amountMinor ?? Money.parse(amountText) ?? 0
        if typed > 0, typed != items.totalMinor { items.setTotal(typed) }
        guard followsItems else { return }
        // Another amount to get back was typed (or none), so it is no longer those items.
        if items.hasOwed, !owedIsWrong, owedMinor != items.owedMinor { items.forgetOwed() }
        divideByItems()
    }

    func move(_ moved: [PlacedItem], to place: ItemPlace) {
        // An expense has one account for what you get back, so the items already there come along.
        if case .owed(let account) = place { owed.account = account }
        changeItems { $0.move(moved, to: place) }
    }

    /// The expense is paid from an account that nothing can be owed to you in (e.g. another currency).
    func owedAccountsChanged() {
        guard followsItems, items.hasOwed, owedAccounts.isEmpty else { return }
        changeItems { $0.forgetOwed() }
    }
}
