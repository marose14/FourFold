import Testing
import UIKit

@MainActor
@Suite("Category symbols")
struct SymbolTests {
    @Test("Every symbol you can choose exists, and is listed once")
    func exist() {
        // Catches a misspelled name, and one of Apple's that is too new for the iPhone the tests run on.
        // The icons for shift types are those for categories, and some more.
        let missing = WorkTime.symbols.filter { name in
            Theme.ownSymbols.contains(name)
                ? UIImage(named: name, in: Bundle(for: TestBook.self), with: nil) == nil
                : UIImage(systemName: name) == nil
        }
        #expect(missing == [])
        #expect(Set(WorkTime.symbols).count == WorkTime.symbols.count)
        #expect(Theme.ownSymbols.isSubset(of: Theme.categorySymbols))
    }
}
