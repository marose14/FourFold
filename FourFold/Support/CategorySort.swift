import SwiftUI
import SwiftData

/// The order of categories, chosen on the Budgets tab. It is used there and everywhere you choose a category.
enum CategorySort: String, CaseIterable, Identifiable {
    case standard, mostUsed, name

    static let key = "categorySort"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return L("Default")
        case .mostUsed: return L("Most transactions")
        case .name: return L("Alphabetical")
        }
    }

    var symbol: String {
        switch self {
        case .standard: return "square.grid.2x2"
        case .mostUsed: return "chart.bar"
        case .name: return "textformat"
        }
    }

    /// - Parameters:
    ///   - categories: in the default order, which also decides between equals.
    ///   - counts: how many transactions each category has (see `counts(in:)`). Only asked for when it is needed.
    func sorted(_ categories: [MoneyCategory], counts: () -> [UUID: Int]) -> [MoneyCategory] {
        switch self {
        case .standard:
            return categories
        case .mostUsed:
            let counts = counts()
            return Self.sort(categories.map { ($0, counts[$0.id] ?? 0) }) { $0 > $1 }
        case .name:
            let locale = LanguageSetting.shared.locale   // Å comes last in Norwegian
            return Self.sort(categories.map { ($0, $0.name) }) {
                $0.compare($1, options: [.caseInsensitive, .numeric], locale: locale) == .orderedAscending
            }
        }
    }

    private static func sort<Value>(_ items: [(MoneyCategory, Value)], by comesFirst: (Value, Value) -> Bool) -> [MoneyCategory] {
        items.enumerated().sorted { a, b in
            if comesFirst(a.element.1, b.element.1) { return true }
            if comesFirst(b.element.1, a.element.1) { return false }
            return a.offset < b.offset
        }
        .map(\.element.0)
    }

    /// How many transactions each category has. One in a sub-category counts for the category it is inside, too,
    /// and one divided across several counts once for each.
    static func counts(in transactions: [MoneyTransaction]) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for t in transactions where t.kind != .transfer {
            var ids: Set<UUID> = []
            for category in t.categoryParts.compactMap(\.category) {
                ids.insert(category.id)
                ids.insert(category.root.id)
            }
            for id in ids { counts[id, default: 0] += 1 }
        }
        return counts
    }
}

/// Every category in the order chosen on the Budgets tab, for screens where you choose one:
///
///     @SortedCategories() private var categories: [MoneyCategory]
///
/// The transactions are counted once per screen, so nothing changes place while you are choosing.
@propertyWrapper
struct SortedCategories: DynamicProperty {
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]
    @AppStorage(CategorySort.key) private var sort: CategorySort = .standard
    @Environment(\.modelContext) private var context
    @State private var counted = Counted()

    private final class Counted {
        var counts: [UUID: Int]?
    }

    init() {}

    var wrappedValue: [MoneyCategory] {
        sort.sorted(categories) {
            if let counts = counted.counts { return counts }
            let counts = CategorySort.counts(in: (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? [])
            counted.counts = counts
            return counts
        }
    }
}
