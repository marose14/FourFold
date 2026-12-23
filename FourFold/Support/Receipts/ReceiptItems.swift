import Foundation

/// An item on a receipt and the category it goes in.
struct PlacedItem: Identifiable {
    let id = UUID()
    var name: String
    var amountMinor: Int
    /// nil when it is not known where it belongs ("Not sorted").
    var category: MoneyCategory?
    /// Put there by you, so the same item goes there next time.
    var isMoved = false
    /// Not something bought: what is missing between the items and the total.
    var isDifference = false
    /// What the receipt called it, when you have corrected the name: that is what the next receipt will say too.
    var receiptName: String?
    /// Half of an item you split: says nothing about where the whole one goes next time.
    var isPart = false
}

extension PlacedItem {
    mutating func rename(_ newName: String) {
        guard newName != name else { return }
        if receiptName == nil { receiptName = name }
        name = newName
    }

    /// Two items instead of this one; the second gets what `first` leaves.
    func split(first: Int, named name: String, in category: MoneyCategory?,
               restNamed restName: String, in restCategory: MoneyCategory?) -> [PlacedItem] {
        [PlacedItem(name: name, amountMinor: first, category: category, isPart: true),
         PlacedItem(name: restName, amountMinor: amountMinor - first, category: restCategory, isPart: true)]
    }

    static func difference(_ amount: Int, in category: MoneyCategory?) -> PlacedItem {
        PlacedItem(name: L("Difference from the total"), amountMinor: amount, category: category, isDifference: true)
    }
}

extension [PlacedItem] {
    /// The ones still waiting for a category.
    var unsorted: [PlacedItem] { filter { $0.category == nil } }

    /// The receipt total, with any difference counted in.
    var totalMinor: Int { reduce(0) { $0 + $1.amountMinor } }

    /// What the items themselves add up to.
    var itemsSum: Int { filter { !$0.isDifference }.totalMinor }

    /// So far from the total that one of them is probably read wrong.
    var isFarFromTotal: Bool { abs(totalMinor - itemsSum) * 5 > totalMinor }

    /// Corrects the total. What the items don't explain is kept as a line of its own, in the category it was in
    /// or else the largest one.
    mutating func setTotal(_ total: Int) {
        let old = first(where: \.isDifference)
        let category = old != nil ? old?.category : parts.first?.category
        removeAll(where: \.isDifference)
        let difference = total - itemsSum
        if difference != 0 { append(.difference(difference, in: category)) }
    }

    /// Adds, changes or removes items. When they added up to the total, the total follows. When they didn't, this is
    /// probably what was wrong: the total from the receipt stays, and the difference gets smaller (or larger).
    mutating func edit(_ change: (inout [PlacedItem]) -> Void) {
        let total = contains(where: \.isDifference) ? totalMinor : nil
        change(&self)
        setTotal(total ?? itemsSum)
    }

    /// Leaves only the categories you picked. With just one, everything goes there; otherwise the items that were
    /// in another one have to be sorted again.
    mutating func keep(in picked: [MoneyCategory]) {
        for index in indices where !picked.contains(where: { $0.id == self[index].category?.id }) {
            self[index].category = picked.count == 1 ? picked[0] : nil
            self[index].isMoved = false
        }
        if let index = firstIndex(where: { $0.isDifference && $0.category == nil }) {
            self[index].category = parts.first?.category ?? picked.first
        }
    }

    /// Puts `new` where `item` is.
    mutating func replace(_ item: PlacedItem, with new: [PlacedItem]) {
        guard let index = firstIndex(where: { $0.id == item.id }) else { return }
        replaceSubrange(index...index, with: new)
    }

    /// Something must be left to pay for.
    func canRemove(_ item: PlacedItem) -> Bool {
        if item.isDifference { return itemsSum > 0 }
        guard contains(where: { !$0.isDifference && $0.id != item.id }) else { return false }
        return contains(where: \.isDifference) || itemsSum > item.amountMinor
    }

    /// What each category comes to, the largest first. Together the receipt total, once everything is sorted.
    var parts: [(category: MoneyCategory, amountMinor: Int)] {
        var parts: [(category: MoneyCategory, amountMinor: Int)] = []
        for item in self {
            guard let category = item.category else { continue }
            if let index = parts.firstIndex(where: { $0.category.id == category.id }) {
                parts[index].amountMinor += item.amountMinor
            } else {
                parts.append((category, item.amountMinor))
            }
        }
        parts.sort { $0.amountMinor > $1.amountMinor }
        // A category can't have less than nothing: a discount left alone is taken off the largest one.
        while parts.count > 1, let last = parts.last, last.amountMinor <= 0 {
            parts.removeLast()
            parts[0].amountMinor += last.amountMinor
        }
        return parts
    }
}

extension Preferences {
    /// Where you moved items on earlier receipts: item name → category id.
    static let itemCategoriesKey = "receiptItemCategories"

    static func categoryID(forItem name: String) -> UUID? {
        guard let key = itemKey(name) else { return nil }
        return itemCategories[key].flatMap(UUID.init)
    }

    static func rememberMovedItems(_ items: [PlacedItem]) {
        var all = itemCategories
        for item in items where item.isMoved && !item.isDifference && !item.isPart {
            guard let category = item.category, !isGift(category), !isTravel(category) else { continue }
            for name in [item.name, item.receiptName] {
                if let key = name.flatMap(itemKey) { all[key] = category.id.uuidString }
            }
        }
        UserDefaults.standard.set(all, forKey: itemCategoriesKey)
    }

    /// Categories marked as gifts. What you buy for others says nothing about where the same thing goes next time.
    static let giftCategoriesKey = "giftCategories"

    /// Marked as a gift or giving category, or inside one.
    static func isGift(_ category: MoneyCategory) -> Bool {
        Giving.isGiving(category) || isMarkedAsGift(category) || (category.parent.map(isMarkedAsGift) ?? false)
    }

    static func isMarkedAsGift(_ category: MoneyCategory) -> Bool {
        UserDefaults.standard.stringArray(forKey: giftCategoriesKey)?.contains(category.id.uuidString) ?? false
    }

    static func markAsGift(_ category: MoneyCategory, _ isGift: Bool) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: giftCategoriesKey) ?? [])
        if isGift { ids.insert(category.id.uuidString) } else { ids.remove(category.id.uuidString) }
        UserDefaults.standard.set(ids.sorted(), forKey: giftCategoriesKey)
    }

    /// Travel destinations. Receipts are only put in one when you choose it: at home, food is not "England 2026 › Food".
    static let travelCategoriesKey = "travelCategories"

    /// A travel destination, or a category inside one.
    static func isTravel(_ category: MoneyCategory) -> Bool {
        isMarkedAsTravel(category) || (category.parent.map(isMarkedAsTravel) ?? false)
    }

    static func isMarkedAsTravel(_ category: MoneyCategory) -> Bool {
        UserDefaults.standard.stringArray(forKey: travelCategoriesKey)?.contains(category.id.uuidString) ?? false
    }

    static func markAsTravel(_ category: MoneyCategory) {
        let ids = Set(UserDefaults.standard.stringArray(forKey: travelCategoriesKey) ?? []).union([category.id.uuidString])
        UserDefaults.standard.set(ids.sorted(), forKey: travelCategoriesKey)
    }

    private static var itemCategories: [String: String] {
        UserDefaults.standard.dictionary(forKey: itemCategoriesKey) as? [String: String] ?? [:]
    }

    /// The words of the name, without sizes and signs: "ZALO ORIGINAL 500ML" and "Zalo original 750 ml" are the same.
    private static func itemKey(_ name: String) -> String? {
        let words = ReceiptParser.plain(name)
            .replacingOccurrences(of: #"\d+(?:[.,]\d+)? ?(?:ml|cl|dl|l|g|kg|stk|pk|cm|m)?(?![a-z])"#, with: " ", options: .regularExpression)
            .split { !$0.isLetter }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }
}
