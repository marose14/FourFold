import Foundation
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Finds the category a receipt belongs in, from your own categories:
/// 1. the one you used before for the same shop, so it learns from what you choose;
/// 2. a category whose name fits a known shop or kind of place (Rema 1000 → Groceries);
/// 3. Apple Intelligence, on phones that have it (it runs on the phone, like the text recognition);
/// 4. a category with a fitting icon.
/// When nothing fits it is left open for you to choose. So is a category with sub-categories, when none of them fits.
///
/// The items on it are sorted in much the same way, one by one (see `place`).
@MainActor
enum ReceiptCategories {
    static func suggest(for info: ReceiptInfo, among categories: [MoneyCategory], in context: ModelContext) async -> MoneyCategory? {
        let usable = usable(categories)
        let choices = usable.filter { !$0.hasSubcategories }
        if let merchant = info.merchant, let used = usedBefore(for: merchant, among: choices, in: context) { return used }
        let topic = topic(of: info)
        if let topic, let named = named(for: topic, among: usable) { return named }
        if let chosen = await askAppleIntelligence(about: info, among: choices) { return chosen }
        return topic.flatMap { topic in
            topic.symbols.lazy.compactMap { symbol in choices.first { $0.symbol == symbol } }.first
        }
    }

    /// Gift categories and travel destinations are never suggested: only you know when something is a gift or from a trip.
    /// In the order they were made, since the first that fits is used: how you sort or move them must not change
    /// what is suggested.
    private static func usable(_ categories: [MoneyCategory]) -> [MoneyCategory] {
        categories.filter {
            $0.kind == .expense && !$0.isArchived && !($0.parent?.isArchived ?? false)
                && !Preferences.isGift($0) && !Preferences.isTravel($0)
        }
        .sorted { ($0.createdAt, $0.sortOrder, $0.name) < ($1.createdAt, $1.sortOrder, $1.name) }
    }

    // MARK: Items

    /// Finds a category for every item on the receipt:
    /// 1. where you moved the same item before;
    /// 2. a category whose name fits what it is (toothpaste → Personal care), see `ReceiptItemWords.swift`;
    /// 3. Apple Intelligence, on phones that have it;
    /// 4. the shop's category (`fallback`). Without one the item is left unsorted, for you to place.
    ///
    /// When it is a restaurant or the like, only the items you moved before are sorted; the others stay together.
    /// - Parameter sorts: false puts everything in `fallback`, the category you chose yourself.
    static func place(_ info: ReceiptInfo, fallback: MoneyCategory?, sorts: Bool = true,
                      among categories: [MoneyCategory]) async -> [PlacedItem] {
        guard !info.items.isEmpty else { return [] }
        let sum = info.items.reduce(0) { $0 + $1.amountMinor }
        // Without a total, the items added up are the best there is.
        let total = info.totalMinor ?? sum
        guard total > 0 else { return [] }
        let difference = total - sum
        var found = [MoneyCategory?](repeating: fallback, count: info.items.count)

        if sorts {
            let usable = usable(categories)
            let choices = usable.filter { !$0.hasSubcategories }
            let shop = topic(of: info)
            let usesWords = shop?.isOneKindOfThing != true
            found = info.items.map { item in
                if item.amountMinor < 0 { return fallback }
                if let moved = movedBefore(item.name, among: choices) { return moved }
                return usesWords ? known(item.name, shop: shop, fallback: fallback, among: usable) : fallback
            }
            if usesWords {
                let unknown = info.items.indices.filter { found[$0] == nil && info.items[$0].amountMinor > 0 }
                let answers = await askAppleIntelligence(about: unknown.map { info.items[$0].name }, shop: info.merchant, among: choices)
                for (index, category) in zip(unknown, answers) { found[index] = category }
            }
        }

        var items = zip(info.items, found).map { item, category in
            PlacedItem(name: item.name, amountMinor: item.amountMinor, category: category ?? fallback)
        }
        // A line that could not be read, or rounding.
        if difference != 0 { items.append(.difference(difference, in: fallback)) }
        return items
    }

    private static func movedBefore(_ name: String, among usable: [MoneyCategory]) -> MoneyCategory? {
        Preferences.categoryID(forItem: name).flatMap { id in usable.first { $0.id == id } }
    }

    private static func known(_ name: String, shop: ReceiptTopic?, fallback: MoneyCategory?,
                              among usable: [MoneyCategory]) -> MoneyCategory? {
        guard let topic = ReceiptTopic.item(named: ReceiptParser.plain(name)) else { return nil }
        if topic == shop, let fallback { return fallback }
        guard let category = named(for: topic, among: usable) else { return nil }
        // Beer goes with the groceries when there is no category for it: in the one you use for this shop.
        if let shop, let fallback, named(for: shop, among: usable)?.id == category.id { return fallback }
        return category
    }

    // MARK: What you chose before

    /// The most used category of the last five expenses from this shop.
    private static func usedBefore(for merchant: String, among usable: [MoneyCategory], in context: ModelContext) -> MoneyCategory? {
        let name = ReceiptParser.plain(merchant)
        guard let firstWord = merchant.split(separator: " ").first.map(String.init) else { return nil }
        let expense = TransactionKind.expense.rawValue
        var descriptor = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate {
                $0.kindRaw == expense
                    && ($0.payee.localizedStandardContains(firstWord) || $0.note.localizedStandardContains(firstWord))
            },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 200

        let recent = ((try? context.fetch(descriptor)) ?? [])
            .filter { isSameShop($0.payee, name) || isSameShop($0.note, name) }
            .compactMap { t in t.category.flatMap { category in usable.first { $0.id == category.id } } }
            .prefix(5)
        var counts: [UUID: Int] = [:]
        for category in recent { counts[category.id, default: 0] += 1 }
        // Equally used: the most recent one (`recent` is newest first).
        guard let most = counts.values.max() else { return nil }
        return recent.first { counts[$0.id] == most }
    }

    /// "Rema 1000", "Rema 1000 taco" and "Rema" are all the shop "rema 1000".
    private static func isSameShop(_ text: String, _ name: String) -> Bool {
        let text = ReceiptParser.plain(text).trimmingCharacters(in: .whitespacesAndNewlines)
        return ReceiptParser.contains(name, in: text) || (text.count >= 4 && name.hasPrefix(text + " "))
    }

    // MARK: Shops and words

    private static func topic(of info: ReceiptInfo) -> ReceiptTopic? {
        let shop = ReceiptParser.plain(info.merchant ?? "")
        let top = ReceiptParser.plain(info.lines.prefix(6).joined(separator: "\n"))
        return ReceiptShop.known(in: shop)?.topic ?? ReceiptTopic.place(in: shop) ?? ReceiptTopic.place(in: top)
    }

    private static func named(for topic: ReceiptTopic, among usable: [MoneyCategory]) -> MoneyCategory? {
        let names = usable.map { (category: $0, name: ReceiptParser.plain($0.name)) }
        for word in topic.categoryWords {
            guard let match = names.first(where: { ReceiptParser.contains(word, in: $0.name) }) else { continue }
            // Its sub-category when that has the exact name: food goes in Groceries › Food.
            if let inside = names.first(where: { $0.category.parent?.id == match.category.id && topic.categoryWords.contains($0.name) }) {
                return inside.category
            }
            if !match.category.hasSubcategories { return match.category }
        }
        return nil
    }

    // MARK: Apple Intelligence

    private static func askAppleIntelligence(about info: ReceiptInfo, among usable: [MoneyCategory]) async -> MoneyCategory? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), !usable.isEmpty, !info.lines.isEmpty,
              case .available = SystemLanguageModel.default.availability else { return nil }
        let byName = Dictionary(usable.map { ($0.fullName, $0) }, uniquingKeysWith: { first, _ in first })
        let none = "None of these"
        // The model can only answer with one of these names.
        let answer = DynamicGenerationSchema(name: "Category", anyOf: byName.keys.sorted() + [none])
        guard let schema = try? GenerationSchema(root: answer, dependencies: []) else { return nil }
        let session = LanguageModelSession(instructions: """
            You sort receipts into spending categories. Look at the shop and at what was bought, and pick the one \
            category that fits best. Prefer a specific category ("Groceries › Food") to a general one ("Groceries"). \
            Answer "\(none)" when no category fits.
            """)
        let text = info.lines.joined(separator: "\n").prefix(1500)
        guard let response = try? await session.respond(to: "Shop: \(info.merchant ?? "unknown")\n\nReceipt:\n\(text)",
                                                        schema: schema, options: GenerationOptions(samplingMode: .greedy)),
              let name = try? response.content.value(String.self) else { return nil }
        return byName[name]
        #else
        return nil
        #endif
    }

    /// One answer per item, nil when it doesn't know. Empty on phones without Apple Intelligence.
    private static func askAppleIntelligence(about items: [String], shop: String?, among usable: [MoneyCategory]) async -> [MoneyCategory?] {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), !usable.isEmpty, !items.isEmpty,
              case .available = SystemLanguageModel.default.availability else { return [] }
        let byName = Dictionary(usable.map { ($0.fullName, $0) }, uniquingKeysWith: { first, _ in first })
        let none = "None of these"
        let category = DynamicGenerationSchema(name: "Category", anyOf: byName.keys.sorted() + [none])
        var answers: [MoneyCategory?] = []
        // A few at a time: the model on the phone can only keep a short text in mind.
        for start in stride(from: 0, to: items.count, by: 15) {
            let batch = Array(items[start..<min(start + 15, items.count)])
            guard !Task.isCancelled else { break }
            let list = DynamicGenerationSchema(name: "Items", properties: batch.indices.map {
                .init(name: "item\($0 + 1)", schema: DynamicGenerationSchema(referenceTo: "Category"))
            })
            guard let schema = try? GenerationSchema(root: list, dependencies: [category]) else { return answers }
            let session = LanguageModelSession(instructions: """
                You sort the items on a shop receipt into spending categories. The names are Norwegian and often shortened. \
                For each item, pick the category that fits what it is. Answer "\(none)" when you are not sure.
                """)
            let text = batch.enumerated().map { "item\($0 + 1): \($1)" }.joined(separator: "\n")
            let response = try? await session.respond(to: "Shop: \(shop ?? "unknown")\n\n\(text)", schema: schema,
                                                      options: GenerationOptions(samplingMode: .greedy))
            answers += batch.indices.map { index in
                (try? response?.content.value(String.self, forProperty: "item\(index + 1)")).flatMap { byName[$0] }
            }
        }
        return answers
        #else
        return []
        #endif
    }
}
