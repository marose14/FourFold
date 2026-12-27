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
    func divideByItems() {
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
    func sortItemsIntoChosen() -> Bool {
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
    func typeAmounts(for categories: [MoneyCategory]) {
        change(.amount)
        chosen = categories
        followsItems = false
        typesAmounts = true
    }

    func setItemsTotal(_ total: Int) {
        items.setTotal(total)
        divideByItems()
    }

    func editItems(_ change: (inout [PlacedItem]) -> Void) {
        items.edit(change)
        divideByItems()
    }

    /// Leaving the price page: the items follow the total that was typed there.
    func useTypedTotal() {
        guard !items.isEmpty, !isTransfer else { return }
        let typed = amountMinor ?? Money.parse(amountText) ?? 0
        if typed > 0, typed != items.totalMinor { items.setTotal(typed) }
        if followsItems { divideByItems() }
    }

    func move(_ moved: [PlacedItem], to category: MoneyCategory) {
        let ids = Set(moved.map(\.id))
        for index in items.indices where ids.contains(items[index].id) {
            items[index].category = category
            items[index].isMoved = true
        }
        divideByItems()
    }
}
