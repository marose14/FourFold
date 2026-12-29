import Foundation
import SwiftData

/// Money you paid for others and get back.
///
/// The part of an expense you get back goes into an account for it (`Account.isOwedToMe`), so it is not counted as your
/// own spending (see `MoneyTransaction.owedMinor`). The balance of that account is what others owe you. When you are
/// paid back, the money is moved on to one of your other accounts with a transfer, which remembers what it was for
/// (`MoneyTransaction.repays`). What is still missing is worked out from those, so deleting a repayment opens it again.
enum Owed {
    /// Something that was put in the account, and how much of it you haven't got back.
    struct Item: Identifiable {
        let transaction: MoneyTransaction
        /// What was put in the account.
        let amountMinor: Int
        let leftMinor: Int
        var id: UUID { transaction.id }
    }

    /// Everything that was put in the account, oldest first.
    /// Money taken out without saying what it was for (e.g. an ordinary transfer) pays back the oldest first.
    static func items(in account: Account) -> [Item] {
        let all = Array(account.allTransactions.reversed())
        var left: [UUID: Int] = [:]
        for t in all where t.signedAmount(for: account) > 0 { left[t.id] = t.signedAmount(for: account) }

        // What was owed before the account was made has no transaction. It counts as the oldest.
        var unplaced = -max(account.openingBalanceMinor, 0)
        for t in all where t.signedAmount(for: account) < 0 {
            var rest = -t.signedAmount(for: account)
            for (id, amount) in t.repays {
                let used = min(amount, rest, left[id] ?? 0)
                guard used > 0 else { continue }
                left[id]? -= used
                rest -= used
            }
            unplaced += rest
        }
        return all.compactMap { t in
            guard var missing = left[t.id] else { return nil }
            if unplaced > 0 {
                let used = min(unplaced, missing)
                missing -= used
                unplaced -= used
            }
            return Item(transaction: t, amountMinor: t.signedAmount(for: account), leftMinor: missing)
        }
    }

    /// What you haven't got back yet, oldest first.
    static func waiting(in account: Account) -> [Item] {
        items(in: account).filter { $0.leftMinor > 0 }
    }

    /// Which of the items `amount` pays back: the oldest first, until it is used up.
    static func shares(of amount: Int, among items: [Item]) -> [UUID: Int] {
        var rest = amount
        var result: [UUID: Int] = [:]
        for item in items where rest > 0 {
            let used = min(rest, item.leftMinor)
            if used > 0 { result[item.id] = used }
            rest -= used
        }
        return result
    }

    /// Moves what you got back from `account` to `target`. The caller saves.
    @discardableResult
    static func payBack(_ amount: Int, for items: [Item], from account: Account, to target: Account, on date: Date,
                        in context: ModelContext) -> MoneyTransaction {
        let t = MoneyTransaction(date: date, amountMinor: amount, kind: .transfer)
        context.insert(t)
        t.account = account
        t.toAccount = target
        t.repays = shares(of: amount, among: items)
        return t
    }
}

extension MoneyTransaction {
    /// What arrives in `toAccount`: all of a transfer, or the part of an expense you get back.
    var movedMinor: Int {
        switch kind {
        case .transfer: return amountMinor
        case .expense: return toAccount == nil ? 0 : owedMinor
        case .income: return 0
        }
    }

    /// What an expense cost you yourself, without the part you get back.
    var spentMinor: Int { kind == .expense ? amountMinor - movedMinor : 0 }

    /// Puts the part of an expense you get back in `account`; nothing (or no account) makes it all your own.
    func setOwed(_ amount: Int, in account: Account?) {
        owedMinor = account == nil ? 0 : amount
        toAccount = amount == 0 ? nil : account
    }

    /// The account it was put in is going away. The money was still spent, so it becomes your own spending.
    func keepAsOwn(in context: ModelContext) {
        let owed = movedMinor
        if isSplit, owed != 0 {
            // The parts have to add up to the whole again.
            let part = CategorySplit(category: nil, amountMinor: owed, sortOrder: (sortedSplits.last?.sortOrder ?? 0) + 1)
            context.insert(part)
            part.transaction = self
        }
        setOwed(0, in: nil)
    }

    /// A repayment: how much of which expenses it pays back, by the id of the transaction.
    var repays: [UUID: Int] {
        get {
            var result: [UUID: Int] = [:]
            for item in repaysRaw.split(separator: ";") {
                let pieces = item.split(separator: "=")
                guard pieces.count == 2, let id = UUID(uuidString: String(pieces[0])), let amount = Int(pieces[1]) else { continue }
                result[id] = amount
            }
            return result
        }
        set {
            repaysRaw = newValue.sorted { $0.key.uuidString < $1.key.uuidString }
                .map { "\($0.key.uuidString)=\($0.value)" }.joined(separator: ";")
        }
    }
}
