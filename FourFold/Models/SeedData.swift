import Foundation
import SwiftData

/// Default categories/accounts for a fresh install, plus optional sample data for trying the app.
@MainActor
enum SeedData {
    /// The names the app gives its own categories and accounts, in English and Norwegian.
    /// Below the line are names from earlier versions, so they still follow a change of language.
    private static let categoryNames: [(english: String, norwegian: String)] = [
        ("Housing", "Bolig"),
        ("Rent", "Husleie"),
        ("Electricity", "Strøm"),
        ("Furniture and decoration", "Møbler og pynt"),
        ("Other expenses", "Andre avgifter"),
        ("Groceries", "Dagligvarer"),
        ("Food", "Mat"),
        ("Eating out", "Spise ute"),
        ("Snacks", "Snacks"),
        ("Other groceries", "Andre dagligvarer"),
        ("Transport", "Transport"),
        ("Subscriptions & phone", "Abonnement og telefon"),
        ("Insurance", "Forsikring"),
        ("Health", "Helse"),
        ("Shopping & clothes", "Shopping og klær"),
        ("Fun & hobbies", "Fritid og hobby"),
        ("Travel", "Reise"),
        ("Charity and generosity", "Veldedighet og raushet"),
        ("Gifts", "Gaver"),
        ("Student loan", "Studielån"),
        ("Fees", "Gebyrer"),
        ("Missing money", "Svinn"),
        ("Other", "Annet"),
        ("Salary", "Lønn"),
        ("Refunds", "Refusjon"),
        ("Other income", "Annen inntekt"),
        // In a travel destination
        ("Soap++", "Såpe++"),
        ("Cafes", "Kafeer"),
        ("Utilities", "Nødvendigheter"),
        ("Shopping", "Shopping"),
        // -----
        ("Rental income", "Leieinntekter"),
        ("Rent / mortgage", "Husleie / boliglån"),
        ("Electricity & utilities", "Strøm og kommunale avgifter"),
        ("Giving", "Gaver og givertjeneste"),
        ("Loan interest & fees", "Lånerenter og gebyrer"),
        ("Loan interest", "Lånerenter"),
    ]
    private static let accountNames: [(english: String, norwegian: String)] = [
        ("Bank account", "Brukskonto"),
        ("Cash", "Kontanter"),
        ("Credit card", "Kredittkort"),
        ("Savings account", "Sparekonto"),
        ("Student loan", "Studielån"),
        (owedAccountName, "Utleggskonto"),
        // -----
        ("Everyday account", "Brukskonto"),
        ("Buffer savings", "Bufferkonto"),
    ]

    /// One of the names above in the chosen language.
    static func name(_ english: String) -> String {
        guard LanguageSetting.shared.current == .norwegian else { return english }
        return (categoryNames + accountNames).first { $0.english == english }?.norwegian ?? english
    }

    /// The category in use that has one of the app's own names, in either language.
    static func category(_ english: String, _ kind: CategoryKind, in categories: [MoneyCategory]) -> MoneyCategory? {
        let names = [english] + categoryNames.filter { $0.english == english }.map(\.norwegian)
        return categories.first { category in
            category.kind == kind && !category.isArchived
                && names.contains { $0.localizedCaseInsensitiveCompare(category.name) == .orderedSame }
        }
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
    @MainActor
    static func renameDefaults(in context: ModelContext) {
        for (category, name) in renames((try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? [], categoryNames, name: \.name) {
            category.name = name
        }
        for (account, name) in renames((try? context.fetch(FetchDescriptor<Account>())) ?? [], accountNames, name: \.name) {
            account.name = name
        }
        context.saveOrWarn()
    }

    /// The account for what you pay for others and get back (see `Owed`).
    private static let owedAccountName = "Owed to me"

    /// Adds that account once, for those who used the app before it was there. If you delete it, it stays away.
    /// The caller saves.
    /// - Returns: whether it was added.
    @discardableResult
    static func addOwedAccountOnce(in context: ModelContext, preferences: UserDefaults = .standard) -> Bool {
        guard !preferences.bool(forKey: Preferences.hasOwedAccountKey),
              let accounts = try? context.fetch(FetchDescriptor<Account>()) else { return false }
        preferences.set(true, forKey: Preferences.hasOwedAccountKey)
        guard !accounts.contains(where: \.isOwedToMe) else { return false }
        insertOwedAccount(into: context, sortOrder: (accounts.map(\.sortOrder).max() ?? -1) + 1)
        return true
    }

    private static func insertOwedAccount(into context: ModelContext, sortOrder: Int) {
        let account = Account(name: name(owedAccountName), type: .other, colorHex: "8587B0", sortOrder: sortOrder)
        account.isOwedToMe = true
        context.insert(account)
    }

    /// The accounts to start with, by their English name.
    static let defaultAccounts: [(name: String, type: AccountType, color: String)] = [
        ("Bank account", .checking, "56656F"),
        ("Cash", .cash, "D9B98C"),
        ("Savings account", .savings, "9BAA92"),
        ("Student loan", .loan, "8A9EA8"),
    ]

    /// Creates a starting set of categories and accounts.
    /// - Parameters:
    ///   - balances: what is in each account now (less than nothing for the loan).
    ///   - hasStudentLoan: false leaves out the loan's account and category. Otherwise they are also put together on the Loans page.
    /// The caller saves.
    static func insertDefaults(into context: ModelContext, balances: [AccountType: Int] = [:], hasStudentLoan: Bool = true) {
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
        _ = category("Rent", .expense, "house.fill", "8A9EA8", parent: housing)
        _ = category("Electricity", .expense, "bolt.fill", "8A9EA8", parent: housing)
        _ = category("Furniture and decoration", .expense, "sofa.fill", "8A9EA8", parent: housing)
        _ = category("Other expenses", .expense, "doc.text.fill", "8A9EA8", parent: housing)
        let groceries = category("Groceries", .expense, "cart.fill", "9BAA92")
        _ = category("Food", .expense, "carrot.fill", "9BAA92", parent: groceries)
        _ = category("Eating out", .expense, "fork.knife", "9BAA92", parent: groceries)
        _ = category("Snacks", .expense, "popcorn.fill", "9BAA92", parent: groceries)
        _ = category("Other groceries", .expense, Theme.toiletRollSymbol, "9BAA92", parent: groceries)
        _ = category("Transport", .expense, "car.fill", "D9B98C")
        _ = category("Subscriptions & phone", .expense, "iphone", "9DB4D3")
        _ = category("Insurance", .expense, "doc.text.fill", "A7C4C2")
        _ = category("Health", .expense, "cross.case.fill", "E3A59B")
        _ = category("Shopping & clothes", .expense, "bag.fill", "D6A6C4")
        _ = category("Fun & hobbies", .expense, "gamecontroller.fill", "B7A6C9")
        _ = category("Travel", .expense, "airplane", "C9C08F")
        // Charity is paid from the giving bucket. Gifts are not, but what is on their receipts isn't remembered either.
        let charity = category("Charity and generosity", .expense, "heart.fill", "CDB4B8")
        charity.isGiving = true
        let gifts = category("Gifts", .expense, "gift.fill", "D6A6C4")
        Preferences.markAsGift(gifts, true)
        let loanCategory = hasStudentLoan ? category("Student loan", .expense, "graduationcap.fill", "9DB4D3") : nil
        _ = category("Fees", .expense, "banknote.fill", "A7C4C2")
        // For when an account has less in it than it should.
        _ = category("Missing money", .expense, "questionmark.circle.fill", "E3A59B")
        _ = category("Other", .expense, "ellipsis.circle.fill", "BFAE9F")

        // Income categories. Nothing is given from gifts, or from money that was yours already.
        _ = category("Salary", .income, "briefcase.fill", "9BAA92")
        Preferences.markAsNonGiving(category("Gifts", .income, "gift.fill", "D6A6C4"), true)
        Preferences.markAsNonGiving(category("Refunds", .income, "arrow.uturn.backward.circle.fill", "A7C4C2"), true)
        _ = category("Other income", .income, "plus.circle.fill", "B9CFB0")

        // Accounts
        for (index, start) in defaultAccounts.enumerated() where start.type != .loan || hasStudentLoan {
            let account = Account(name: name(start.name), type: start.type, openingBalanceMinor: balances[start.type] ?? 0,
                                  colorHex: start.color, sortOrder: index)
            context.insert(account)
            if start.type == .loan {
                context.insert(MortgageGroup(name: account.name, accountID: account.id, categoryID: loanCategory?.id))
            }
        }
        insertOwedAccount(into: context, sortOrder: defaultAccounts.count)
    }

    /// Creates a category for a trip, e.g. "England 2026", with its own set of sub-categories.
    @MainActor
    static func insertTravelDestination(named name: String, into context: ModelContext) -> MoneyCategory {
        let color = "C9C08F"
        var order = ((try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []).map(\.sortOrder).max() ?? -1
        func category(_ name: String, _ symbol: String) -> MoneyCategory {
            order += 1
            let c = MoneyCategory(name: name, kind: .expense, symbol: symbol, colorHex: color, sortOrder: order)
            context.insert(c)
            return c
        }
        let trip = category(name, "airplane")
        for (name, symbol) in [("Transport", "bus.fill"), ("Soap++", "bubbles.and.sparkles.fill"), ("Gifts", "gift.fill"),
                               ("Housing", "bed.double.fill"), ("Food", "fork.knife"), ("Cafes", "cup.and.saucer.fill"),
                               ("Utilities", "backpack.fill"), ("Shopping", "bag.fill")] {
            category(Self.name(name), symbol).parent = trip
        }
        Preferences.markAsTravel(trip)
        context.saveOrWarn()
        return trip
    }

    /// Adds 12 months of realistic-looking data so the charts have something to show.
    /// - Returns: false when it could not be saved yet.
    @MainActor @discardableResult
    static func insertSampleData(into context: ModelContext) -> Bool {
        let categories = (try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []
        /// The first of these names there is a category for (the later ones are from earlier versions).
        func cat(_ names: String...) -> MoneyCategory? {
            names.lazy.compactMap { name in categories.first { $0.name == Self.name(name) } ?? categories.first { $0.name == name } }.first
        }

        var accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let isEmpty = (try? context.fetchCount(FetchDescriptor<MoneyTransaction>())) == 0
        func account(_ type: AccountType, name: String, opening: Int, color: String) -> Account {
            let start = Calendar.current.date(byAdding: .month, value: -12, to: .now) ?? .now
            if let existing = accounts.first(where: { $0.type == type }) {
                // A default account that isn't in use yet gets a starting balance too, or the loan would be paid back at once.
                if isEmpty && existing.openingBalanceMinor == 0 {
                    existing.openingBalanceMinor = opening
                    existing.openingDate = start
                }
                return existing
            }
            let a = Account(name: Self.name(name), type: type, openingBalanceMinor: opening, openingDate: start,
                            colorHex: color, sortOrder: accounts.count)
            context.insert(a)
            accounts.append(a)
            return a
        }
        let everyday = account(.checking, name: "Bank account", opening: 15_000_00, color: "56656F")
        let savings = account(.savings, name: "Savings account", opening: 40_000_00, color: "9BAA92")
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
            add(.expense, 12_500_00, day: 1, month: month, from: everyday, category: cat("Rent", "Rent / mortgage"), payee: "Landlord")
            add(.expense, Int.random(in: 600_00...1_800_00, using: &rng), day: 10, month: month, from: everyday,
                category: cat("Electricity", "Electricity & utilities"), payee: "Power company")
            add(.expense, 449_00, day: 5, month: month, from: card, category: cat("Subscriptions & phone"), payee: "Mobile plan")
            add(.expense, 1_200_00, day: 3, month: month, from: everyday, category: cat("Charity and generosity", "Giving"), payee: "Red Cross")
            add(.expense, 1_600_00, day: 18, month: month, from: everyday, category: cat("Charity and generosity", "Giving"), payee: "Church")
            for _ in 0..<Int.random(in: 6...10, using: &rng) {
                add(.expense, Int.random(in: 150_00...1_200_00, using: &rng), day: Int.random(in: 1...28, using: &rng),
                    month: month, from: card, category: cat("Food", "Groceries"),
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
            add(.expense, 1_050_00, day: 15, month: month, from: everyday, category: cat("Student loan", "Loan interest & fees"), payee: "Lånekassen interest")
            add(.transfer, 2_500_00, day: 15, month: month, from: everyday, to: loan, category: nil, payee: "Loan repayment")
            add(.transfer, 3_000_00, day: 26, month: month, from: everyday, to: savings, category: nil, payee: "Monthly saving")
            add(.transfer, 7_000_00, day: 27, month: month, from: everyday, to: card, category: nil, payee: "Pay credit card")
        }
        return context.saveOrWarn()
    }

    /// Deletes every record in the database. The caller saves.
    static func deleteEverything(in context: ModelContext) throws {
        for b in try context.fetch(FetchDescriptor<RecurringBill>()) { context.delete(b) }
        for m in try context.fetch(FetchDescriptor<MortgageGroup>()) { context.delete(m) }
        for s in try context.fetch(FetchDescriptor<CategorySplit>()) { context.delete(s) }
        for r in try context.fetch(FetchDescriptor<Receipt>()) { context.delete(r) }
        for t in try context.fetch(FetchDescriptor<MoneyTransaction>()) { context.delete(t) }
        for b in try context.fetch(FetchDescriptor<Budget>()) { context.delete(b) }
        for c in try context.fetch(FetchDescriptor<MoneyCategory>()) { context.delete(c) }
        for a in try context.fetch(FetchDescriptor<Account>()) { context.delete(a) }
        try WorkTimeBackup.deleteEverything(in: context)
    }
}
