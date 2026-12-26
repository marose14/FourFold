import Foundation

extension [MoneyCategory] {
    /// The categories to choose from, each top-level one followed by its sub-categories.
    /// Archived ones are left out, except those in `archived` (the ones already in use where the list is shown).
    func grouped(_ kind: CategoryKind, withArchived archived: Set<UUID> = []) -> [MoneyCategory] {
        let usable = filter { $0.kind == kind && (!$0.isArchived || archived.contains($0.id)) }
        return usable.filter { $0.parent == nil }.flatMap { top in
            [top] + usable.filter { $0.parent?.id == top.id }
        }
    }
}

extension MoneyCategory {
    /// The name in a picker, where sub-categories are moved in under the one they are in.
    var indentedName: String { parent == nil ? name : "    \(name)" }

    /// Several categories as one title: "Food", "Food & Household", "Food, Household & Snacks", "Food +3".
    static func title(of names: [String]) -> String {
        switch names.count {
        case 0: return L("Uncategorized")
        case 1: return names[0]
        case 2: return "\(names[0]) & \(names[1])"
        case 3: return "\(names[0]), \(names[1]) & \(names[2])"
        default: return "\(names[0]) +\(names.count - 1)"
        }
    }
}

extension String {
    /// The first line with something on it, or "" when there is none. A description is shown by it in lists.
    var firstLine: String { split(separator: "\n").first.map(String.init) ?? "" }
}
