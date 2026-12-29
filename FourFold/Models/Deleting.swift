import Foundation
import SwiftData

/// Deleting something together with what belongs to it. iOS 17 ignores the models' `.cascade` rules,
/// so a plain `delete` leaves receipts, split parts, an account's transactions and sub-categories behind.
/// Use `remove` for these models; on newer versions it does the same as the rules.
extension ModelContext {
    /// The transaction, its receipt and its split parts.
    func remove(_ transaction: MoneyTransaction) {
        if let receipt = transaction.receipt { delete(receipt) }
        for part in transaction.splits ?? [] { delete(part) }
        delete(transaction)
    }

    /// The account and every transaction in it, transfers to and from it included
    /// (which changes the balance of the accounts in `transferPartners`). Expenses in other accounts with a part you
    /// were to get back into this one are kept, as your own spending.
    func remove(_ account: Account) {
        let own = account.transactions ?? [], incoming = account.incomingTransfers ?? []
        for expense in incoming where expense.kind == .expense { expense.keepAsOwn(in: self) }
        let all = Set(own + incoming.filter { $0.kind != .expense })
        for transaction in all { remove(transaction) }
        delete(account)
    }

    /// The category, its sub-categories and their budgets. Its transactions stay, without a category.
    func remove(_ category: MoneyCategory) {
        for child in category.children ?? [] { remove(child) }
        for budget in category.budgets ?? [] { delete(budget) }
        delete(category)
    }

    /// Clears receipts and split parts whose transaction was deleted earlier on iOS 17.
    /// Nothing in the app shows them; they only take up space. So no warning if it can't be saved: it is tried
    /// again the next time.
    func clearLeftovers() {
        let receipts = (try? fetch(FetchDescriptor<Receipt>(predicate: #Predicate { $0.transaction == nil }))) ?? []
        let parts = (try? fetch(FetchDescriptor<CategorySplit>(predicate: #Predicate { $0.transaction == nil }))) ?? []
        guard !receipts.isEmpty || !parts.isEmpty else { return }
        for receipt in receipts { delete(receipt) }
        for part in parts { delete(part) }
        try? save()
    }
}

extension Account {
    /// The other accounts money was moved to or from, by name.
    var transferPartners: [Account] {
        let partners = (transactions ?? []).compactMap(\.toAccount)
            + (incomingTransfers ?? []).filter { $0.kind == .transfer }.compactMap(\.account)
        return Set(partners).subtracting([self]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
