import Foundation
import SwiftData

/// Default categories/accounts for a fresh install, plus optional sample data for trying the app.
@MainActor
enum SeedData {
    /// The names the app gives its own categories and accounts, in English and Norwegian.
    private static let categoryNames: [(english: String, norwegian: String)] = [
        ("Housing", "Bolig"),
        ("Rent / mortgage", "Husleie / boliglån"),
        ("Electricity & utilities", "Strøm og kommunale avgifter"),
        ("Food", "Mat"),
        ("Groceries", "Dagligvarer"),
        ("Eating out", "Spise ute"),
        ("Transport", "Transport"),
        ("Subscriptions & phone", "Abonnement og telefon"),
        ("Insurance", "Forsikring"),
        ("Health", "Helse"),
        ("Shopping & clothes", "Shopping og klær"),
        ("Fun & hobbies", "Fritid og hobby"),
        ("Travel", "Reise"),
        ("Giving", "Gaver og givertjeneste"),
        ("Loan interest & fees", "Lånerenter og gebyrer"),
        ("Other", "Annet"),
        ("Salary", "Lønn"),
        ("Refunds", "Refusjon"),
        ("Other income", "Annen inntekt"),
    ]
    private static let accountNames: [(english: String, norwegian: String)] = [
        ("Everyday account", "Brukskonto"),
        ("Buffer savings", "Bufferkonto"),
        ("Credit card", "Kredittkort"),
        ("Student loan", "Studielån"),
    ]

    /// One of the names above in the chosen language.
    private static func name(_ english: String) -> String {
        guard LanguageSetting.shared.current == .norwegian else { return english }
        return (categoryNames + accountNames).first { $0.english == english }?.norwegian ?? english
    }

    /// The categories and accounts that still have the app's own name in the other language, with their new name.
    private static func renames<Item>(_ items: [Item], _ names: [(english: String, norwegian: String)],
                                      name: (Item) -> String) -> [(item: Item, name: String)] {
        let toNorwegian = LanguageSetting.shared.current == .norwegian
        return items.compactMap { item in
            guard let pair = names.first(where: { (toNorwegian ? $0.english : $0.norwegian) == name(item) }),
                  pair.english != pair.norwegian else { return nil }
            return (item, toNorwegian ? pair.norwegian : pair.english)
        }
    }

    /// How many categories and accounts `renameDefaults` would rename.
    static func defaultsToRename(in context: ModelContext) -> Int {
        let categories = (try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        return renames(categories, categoryNames, name: \.name).count + renames(accounts, accountNames, name: \.name).count
    }

    /// Gives the app's own categories and accounts their name in the chosen language. Other names are left alone.
    static func renameDefaults(in context: ModelContext) {
        for (category, name) in renames((try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? [], categoryNames, name: \.name) {
            category.name = name
        }
        for (account, name) in renames((try? context.fetch(FetchDescriptor<Account>())) ?? [], accountNames, name: \.name) {
            account.name = name
        }
        try? context.save()
    }

    /// Creates a starting set of categories (with "Giving" as the giving category) and one everyday account.
    static func insertDefaults(into context: ModelContext) {
        var order = 0
        func category(_ name: String, _ kind: CategoryKind, _ symbol: String, _ color: String,
                      parent: MoneyCategory? = nil) -> MoneyCategory {
            let c = MoneyCategory(name: Self.name(name), kind: kind, symbol: symbol, colorHex: color, sortOrder: order)
            order += 1
            context.insert(c)
            c.parent = parent
            return c
        }

        // Expense categories (some with sub-categories)
        let housing = category("Housing", .expense, "house.fill", "8A9EA8")
        _ = category("Rent / mortgage", .expense, "house.fill", "8A9EA8", parent: housing)
        _ = category("Electricity & utilities", .expense, "bolt.fill", "8A9EA8", parent: housing)
        let food = category("Food", .expense, "cart.fill", "9BAA92")
        _ = category("Groceries", .expense, "cart.fill", "9BAA92", parent: food)
        _ = category("Eating out", .expense, "fork.knife", "9BAA92", parent: food)
        _ = category("Transport", .expense, "car.fill", "D9B98C")
        _ = category("Subscriptions & phone", .expense, "iphone", "9DB4D3")
        _ = category("Insurance", .expense, "doc.text.fill", "A7C4C2")
        _ = category("Health", .expense, "cross.case.fill", "E3A59B")
        _ = category("Shopping & clothes", .expense, "bag.fill", "D6A6C4")
        _ = category("Fun & hobbies", .expense, "gamecontroller.fill", "B7A6C9")
        _ = category("Travel", .expense, "airplane", "C9C08F")
        let giving = category("Giving", .expense, "heart.fill", "CDB4B8")
        giving.isGiving = true
        _ = category("Loan interest & fees", .expense, "percent", "56656F")
        _ = category("Other", .expense, "ellipsis.circle.fill", "BFAE9F")

        // Income categories
        _ = category("Salary", .income, "briefcase.fill", "9BAA92")
        _ = category("Refunds", .income, "arrow.uturn.backward.circle.fill", "A7C4C2")
        _ = category("Other income", .income, "plus.circle.fill", "B9CFB0")

        // One account to start with
        let account = Account(name: name("Everyday account"), type: .checking, colorHex: "56656F", sortOrder: 0)
        context.insert(account)

        try? context.save()
    }

    /// Adds 12 months of realistic-looking data so the charts have something to show.
    static func insertSampleData(into context: ModelContext) {
        let categories = (try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []
        func cat(_ name: String) -> MoneyCategory? { categories.first { $0.name == Self.name(name) } ?? categories.first { $0.name == name } }

        var accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        func account(_ type: AccountType, name: String, opening: Int, color: String) -> Account {
            if let existing = accounts.first(where: { $0.type == type }) { return existing }
            let a = Account(name: Self.name(name), type: type, openingBalanceMinor: opening,
                            openingDate: Calendar.current.date(byAdding: .month, value: -12, to: .now) ?? .now,
                            colorHex: color, sortOrder: accounts.count)
            context.insert(a)
            accounts.append(a)
            return a
        }
        let everyday = account(.checking, name: "Everyday account", opening: 15_000_00, color: "56656F")
        let savings = account(.savings, name: "Buffer savings", opening: 40_000_00, color: "9BAA92")
        let card = account(.creditCard, name: "Credit card", opening: 0, color: "CDB4B8")
        let loan = account(.loan, name: "Student loan", opening: -250_000_00, color: "8A9EA8")
        card.creditLimitMinor = 30_000_00
        loan.interestRate = 5.2

        var rng = SystemRandomNumberGenerator()
        let calendar = Calendar.current
        let thisMonth = Stats.month(containing: .now).start

        func add(_ kind: TransactionKind, _ amount: Int, day: Int, month: Date, from: Account,
                 to: Account? = nil, category: MoneyCategory?, payee: String, givePercent: Double = 0) {
            guard let date = calendar.date(byAdding: .day, value: day - 1, to: month), date <= .now else { return }
            let t = MoneyTransaction(date: date, amountMinor: amount, kind: kind, payee: payee)
            t.givePercent = givePercent
            context.insert(t)
            t.account = from
            t.toAccount = to
            t.category = category
        }

        for offset in 0..<12 {
            guard let month = calendar.date(byAdding: .month, value: -offset, to: thisMonth) else { continue }
            add(.income, 43_829_00, day: 25, month: month, from: everyday, category: cat("Salary"), payee: "Employer AS",
                givePercent: Preferences.defaultGivePercent)
            add(.expense, 12_500_00, day: 1, month: month, from: everyday, category: cat("Rent / mortgage"), payee: "Landlord")
            add(.expense, Int.random(in: 600_00...1_800_00, using: &rng), day: 10, month: month, from: everyday,
                category: cat("Electricity & utilities"), payee: "Power company")
            add(.expense, 449_00, day: 5, month: month, from: card, category: cat("Subscriptions & phone"), payee: "Mobile plan")
            add(.expense, 1_200_00, day: 3, month: month, from: everyday, category: cat("Giving"), payee: "Red Cross")
            add(.expense, 1_600_00, day: 18, month: month, from: everyday, category: cat("Giving"), payee: "Church")
            for _ in 0..<Int.random(in: 6...10, using: &rng) {
                add(.expense, Int.random(in: 150_00...1_200_00, using: &rng), day: Int.random(in: 1...28, using: &rng),
                    month: month, from: card, category: cat("Groceries"),
                    payee: ["Rema 1000", "Kiwi", "Meny", "Coop Extra"].randomElement(using: &rng) ?? "Shop")
            }
            for _ in 0..<Int.random(in: 1...4, using: &rng) {
                add(.expense, Int.random(in: 200_00...900_00, using: &rng), day: Int.random(in: 1...28, using: &rng),
                    month: month, from: card, category: cat("Eating out"), payee: "Restaurant")
            }
            add(.expense, Int.random(in: 500_00...3_500_00, using: &rng), day: 14, month: month, from: card,
                category: cat("Shopping & clothes"), payee: "Online store")
            add(.expense, 890_00, day: 2, month: month, from: everyday, category: cat("Transport"), payee: "Monthly ticket")
            if Bool.random(using: &rng) {
                add(.expense, Int.random(in: 2_000_00...9_000_00, using: &rng), day: 20, month: month, from: card,
                    category: cat("Travel"), payee: "Airline")
            }
            add(.expense, 1_050_00, day: 15, month: month, from: everyday, category: cat("Loan interest & fees"), payee: "Lånekassen interest")
            add(.transfer, 2_500_00, day: 15, month: month, from: everyday, to: loan, category: nil, payee: "Loan repayment")
            add(.transfer, 3_000_00, day: 26, month: month, from: everyday, to: savings, category: nil, payee: "Monthly saving")
            add(.transfer, 7_000_00, day: 27, month: month, from: everyday, to: card, category: nil, payee: "Pay credit card")
        }
        try? context.save()
    }

    /// Deletes every record in the database.
    static func deleteEverything(in context: ModelContext) throws {
        for b in try context.fetch(FetchDescriptor<RecurringBill>()) { context.delete(b) }
        for m in try context.fetch(FetchDescriptor<MortgageGroup>()) { context.delete(m) }
        for s in try context.fetch(FetchDescriptor<CategorySplit>()) { context.delete(s) }
        for r in try context.fetch(FetchDescriptor<Receipt>()) { context.delete(r) }
        for t in try context.fetch(FetchDescriptor<MoneyTransaction>()) { context.delete(t) }
        for b in try context.fetch(FetchDescriptor<Budget>()) { context.delete(b) }
        for c in try context.fetch(FetchDescriptor<MoneyCategory>()) { context.delete(c) }
        for a in try context.fetch(FetchDescriptor<Account>()) { context.delete(a) }
        try context.save()
    }
}
