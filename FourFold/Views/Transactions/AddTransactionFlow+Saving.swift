import SwiftUI
import SwiftData

/// Saving, and opening a transaction or a bill that is already saved.
extension AddTransactionFlow {
    // MARK: Saving

    func save() {
        switch purpose {
        case .transaction: saveTransaction(paying: nil, due: nil)
        case .payBill(let bill, let due): saveTransaction(paying: bill, due: due)
        case .newBill:
            let bill = RecurringBill(name: "", kind: .expense, amountMinor: nil, startDate: date)
            context.insert(bill)
            saveBill(bill)
        case .editBill(let bill): saveBill(bill)
        case .edit(let transaction): saveChanges(to: transaction)
        }
    }

    func saveBill(_ bill: RecurringBill) {
        guard let account else { return }
        let total = leavesPriceOpen ? nil : amountMinor
        if total == nil && !leavesPriceOpen { return }
        if isTransfer && (toAccount == nil || toAccount?.id == account.id) { return }
        bill.name = ""   // the description is the title now
        bill.kind = isTransfer ? .transfer : (kind == .income ? .income : .expense)
        bill.amountMinor = total
        bill.setSchedule(start: date, frequency: frequency)
        bill.accountID = account.id
        bill.toAccountID = isTransfer ? toAccount?.id : nil
        if isTransfer {
            bill.parts = []
        } else if isDividing && !leavesPriceOpen {
            bill.parts = split.parts.compactMap { part in
                part.category.map { RecurringBill.Part(categoryID: $0.id, amountMinor: part.amountMinor) }
            }
        } else {
            bill.parts = chosen.map { RecurringBill.Part(categoryID: $0.id, amountMinor: total ?? 0) }
        }
        bill.givePercent = kind == .income && !isTransfer ? givePercent : 0
        bill.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        context.saveOrWarn()
        dismiss()
    }

    func saveTransaction(paying bill: RecurringBill?, due: Date?) {
        guard let amountMinor, let account else { return }
        if isTransfer && (toAccount == nil || toAccount?.id == account.id) { return }
        let t = MoneyTransaction(date: date, amountMinor: amountMinor,
                                 kind: isTransfer ? .transfer : (kind == .income ? .income : .expense))
        context.insert(t)
        t.account = account
        if isTransfer {
            t.toAccount = toAccount
        } else if isDividing {
            t.setCategoryParts(split.parts, in: context)
        } else {
            t.category = chosen.first
        }
        if !isTransfer { t.setOwed(owedMinor ?? 0, in: owedAccount) }
        t.givePercent = kind == .income && !isTransfer ? givePercent : 0
        t.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if canHaveReceipt {
            t.payee = payee.trimmingCharacters(in: .whitespacesAndNewlines)
            t.setReceipt(receipt, in: context)
            Preferences.rememberMovedItems(items)
        }
        if let bill, let due {
            t.billID = bill.id
            t.billDueDate = Calendar.current.startOfDay(for: due)
        } else {
            // Money moved out of savings doesn't make the next expense start there.
            if !isTransfer { Preferences.rememberAccount(account, for: kind) }
            if remembersDate { Preferences.rememberDate(date) }
        }
        context.saveOrWarn()
        dismiss()
    }

    // MARK: Saved transactions

    /// What a saved transaction was when it was opened. Kept apart from the transaction, which can be deleted
    /// while this page is still closing.
    struct Original {
        let amountMinor: Int
        /// Its categories, each once.
        let chosen: [MoneyCategory]
        let partTexts: [UUID: String]
        /// The divided amount, including parts whose category was deleted.
        let parts: [(category: MoneyCategory?, amountMinor: Int)]
        /// Its categories and the ones they are in.
        let categoryIDs: Set<UUID>
        let accountIDs: Set<UUID>
        let receiptID: UUID?
        let owedMinor: Int
        let owedAccountID: UUID?

        init(_ t: MoneyTransaction) {
            amountMinor = t.amountMinor
            owedMinor = t.kind == .expense ? t.movedMinor : 0
            owedAccountID = owedMinor == 0 ? nil : t.toAccount?.id
            let parts = t.kind == .transfer ? [] : t.categoryParts
            self.parts = t.isSplit ? parts.map { ($0.category, $0.amountMinor) } : []
            var chosen: [MoneyCategory] = []
            var sums: [UUID: Int] = [:]
            for part in parts {
                guard let category = part.category else { continue }
                if sums[category.id] == nil { chosen.append(category) }
                sums[category.id, default: 0] += part.amountMinor
            }
            self.chosen = chosen
            partTexts = chosen.count > 1 ? sums.mapValues { Money.editableString($0) } : [:]
            categoryIDs = Set(chosen.map(\.id) + chosen.compactMap { $0.parent?.id })
            accountIDs = Set([t.account?.id, t.toAccount?.id].compactMap { $0 })
            receiptID = t.receipt?.id
        }
    }

    enum AfterDetails { case stay, close, delete }

    /// The amount and the categories of the saved transaction are as they were, so saving leaves them alone.
    var keepsAmounts: Bool {
        guard let original else { return false }
        return chosen.map(\.id) == original.chosen.map(\.id)
            && Money.parse(amountText) == original.amountMinor
            && owedMinor == original.owedMinor
            && chosen.allSatisfy {
                SplitAmounts.evaluate(partTexts[$0.id] ?? "") == SplitAmounts.evaluate(original.partTexts[$0.id] ?? "")
            }
    }

    /// The parts to show as they were saved, when the category of one of them was deleted.
    var savedParts: [(category: MoneyCategory?, amountMinor: Int)]? {
        guard let original, keepsAmounts, original.parts.contains(where: { $0.category == nil }) else { return nil }
        return original.parts
    }

    private func prefill(from t: MoneyTransaction) {
        let original = Original(t)
        self.original = original
        chosen = original.chosen
        partTexts = original.partTexts
        amountText = Money.editableString(t.amountMinor)
        date = t.date
        account = t.account
        toAccount = isTransfer ? t.toAccount : nil
        if original.owedMinor != 0 {
            owed = OwedChoice(isOn: true, text: Money.editableString(original.owedMinor), account: t.toAccount)
        }
        chosenGivePercent = t.givePercent
        note = t.note
        payee = t.payee
        receipt = t.receipt?.file
    }

    /// The "…" at the top right of a saved transaction.
    var transactionMenu: some View {
        Menu {
            Button(L("Edit \(savedKind.title.lowercased())"), systemImage: "pencil") {
                noteFocused = false
                payeeFocused = false
                showsAllDetails = true
            }
            if canHaveReceipt, receipt == nil {
                Menu(L("Add receipt"), systemImage: "doc.text.viewfinder") { ReceiptWayButtons(way: $receiptWay) }
            }
            if !isTransfer, !showsPayee {
                Button(kind == .income ? L("Add payer") : L("Add payee"), systemImage: "person", action: addPayee)
            }
            Button(L("Delete transaction"), systemImage: "trash", role: .destructive) { confirmsDelete = true }
        } label: {
            ToolbarIcon(symbol: "ellipsis")
        }
        .menuOrder(.fixed)
        .accessibilityLabel(L("More"))
        .addsReceipt($receiptWay, onPick: scan)
    }

    private var savedKind: TransactionKind { isTransfer ? .transfer : kind == .income ? .income : .expense }

    /// Shows the empty box, ready to type in. It goes away again if it is left empty.
    private func addPayee() {
        withAnimation { addsPayee = true }
        // Once the box is there and the menu is gone.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { payeeFocused = true }
    }

    /// Everything on one page, with what was changed on the summary so far.
    @ViewBuilder
    var allDetails: some View {
        if case .edit(let transaction) = purpose {
            let parts = savedParts ?? (isDividing ? split.parts : [])
            TransactionEditor(existing: transaction, draft: TransactionEditor.Draft(
                amountText: amountText, date: date, account: account, toAccount: toAccount,
                category: parts.isEmpty ? chosen.first : nil,
                parts: parts.map { EditorPart(category: $0.category, amountText: Money.editableString($0.amountMinor)) },
                payee: payee, note: note, givePercent: givePercent,
                receipt: receipt, changesReceipt: receipt?.id != original?.receiptID,
                owed: usesOwed ? OwedChoice(isOn: true, text: owed.text, account: owedAccount) : OwedChoice()),
                              onSave: { afterDetails = .close }, onDelete: { afterDetails = .delete })
        }
    }

    /// What is left to get back of the saved expense that is open. nil while that part is being changed.
    var savedOwed: Owed.Item? {
        guard case .edit(let transaction) = purpose, let original, original.owedMinor != 0,
              owedMinor == original.owedMinor, let account = transaction.toAccount, account.id == owedAccount?.id else { return nil }
        return Owed.items(in: account).first { $0.id == transaction.id }
    }

    @ViewBuilder
    var paidBackPage: some View {
        if case .edit(let transaction) = purpose, let account = transaction.toAccount {
            PaidBackView(account: account, transactionID: transaction.id)
        }
    }

    func detailsClosed() {
        switch afterDetails {
        case .stay: break
        case .close: dismiss()
        case .delete: deleteTransaction()
        }
    }

    func deleteTransaction() {
        guard case .edit(let transaction) = purpose else { return }
        context.remove(transaction)
        context.saveOrWarn()
        dismiss()
    }

    func saveChanges(to t: MoneyTransaction) {
        guard let amountMinor, let account else { return }
        if isTransfer && (toAccount == nil || toAccount?.id == account.id) { return }
        if !keepsAmounts {
            t.amountMinor = amountMinor
            if isDividing {
                t.setCategoryParts(split.parts, in: context)
            } else {
                if t.isSplit { t.setCategoryParts([], in: context) }
                t.category = isTransfer ? nil : chosen.first
            }
        }
        t.date = date
        t.account = account
        if isTransfer {
            t.toAccount = toAccount
        } else {
            t.setOwed(owedMinor ?? 0, in: owedAccount)
        }
        t.givePercent = kind == .income && !isTransfer ? givePercent : 0
        t.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        t.payee = payee.trimmingCharacters(in: .whitespacesAndNewlines)
        if receipt?.id != original?.receiptID { t.setReceipt(receipt, in: context) }
        t.updatedAt = .now
        context.saveOrWarn()
        dismiss()
    }

    /// Fills in the steps from the bill being changed or paid, or the saved transaction.
    func prefillFromBill() {
        guard !didPrefill else { return }
        didPrefill = true
        let bill: RecurringBill
        switch purpose {
        case .transaction, .newBill: return
        case .edit(let transaction):
            prefill(from: transaction)
            return
        case .editBill(let b):
            bill = b
            priceVaries = !b.hasFixedPrice
            date = b.startDate
            frequency = b.frequency
        case .payBill(let b, let due):
            bill = b
            // Paying early (before the due date) is dated today.
            date = min(due, Calendar.current.startOfDay(for: .now)) == due ? due : .now
        }
        kind = bill.categoryKind
        isTransfer = bill.isTransfer
        chosen = isTransfer ? [] : bill.categories(in: categories)
        account = activeAccounts.first { $0.id == bill.accountID }
        toAccount = bill.isTransfer ? activeAccounts.first { $0.id == bill.toAccountID } : nil
        chosenGivePercent = bill.givePercent
        // Bills made before the name field was removed keep their name as the description.
        note = bill.note.isEmpty ? bill.name : bill.note
        let monthPrice: Int? = {
            if case .payBill(_, let due) = purpose { return bill.price(for: due) }
            return bill.amountMinor
        }()
        if let total = monthPrice {
            amountText = Money.editableString(total)
            // The saved parts only fit the bill's usual price; a month with its own price is divided anew.
            if chosen.count > 1, total == bill.amountMinor {
                for part in bill.parts where part.amountMinor > 0 {
                    partTexts[part.categoryID] = Money.editableString(part.amountMinor)
                }
            }
        }
    }
}
