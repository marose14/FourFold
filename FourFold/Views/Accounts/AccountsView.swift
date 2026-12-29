import SwiftUI
import SwiftData

/// Tab 2: all accounts in their sections (`AccountGroup`), the total,
/// what is in the gift bucket, and what others owe you.
struct AccountsView: View {
    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.name)])
    private var accounts: [Account]
    @Query(sort: \MoneyTransaction.date) private var transactions: [MoneyTransaction]

    @Environment(\.modelContext) private var context
    @State private var sheet: AccountsSheet?
    @State private var showArchived = false
    @State private var pendingDelete: Account?

    private var visible: [Account] {
        accounts.filter { showArchived || !$0.isArchived }
    }
    /// Money others owe you has its own card, below the gift bucket.
    private var tiles: [Account] { visible.filter { !$0.isOwedToMe } }
    private var owedAccounts: [Account] { visible.filter(\.isOwedToMe) }

    var body: some View {
        let counted = Account.counted(accounts)
        let total = counted.accounts.filter { !$0.isArchived }.reduce(0) { $0 + $1.balanceMinor }
        let leftOut = counted.leftOut.filter { !$0.isArchived }

        NavigationStack {
            VStack(spacing: 0) {
                topBar

                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.l) {
                        HStack(alignment: .center) {
                            HeadlineValue(label: L("Total"),
                                          value: Money.format(total, currency: counted.currency, decimals: true),
                                          valueColor: total >= 0 ? Theme.ink : Theme.expenseText)
                            Spacer()
                            ToolbarIconButton(symbol: "arrow.left.arrow.right",
                                              accessibilityLabel: L("Transfer between accounts")) {
                                sheet = .transfer
                            }
                        }

                        if !leftOut.isEmpty {
                            OtherCurrencyNote(accounts: leftOut)
                                .padding(.top, -Spacing.s)
                        }

                        if tiles.isEmpty {
                            emptyState
                        } else {
                            ForEach(AccountGroup.allCases) { group in
                                let items = tiles.filter { $0.type.group == group }
                                if !items.isEmpty {
                                    TileSection(title: group.title, items: items, onMove: { account, target in
                                        context.move(account, to: target, in: accounts)
                                    }) { account in
                                        tile(for: account)
                                    }
                                }
                            }
                        }

                        VStack(spacing: Spacing.m) {
                            summary
                            ForEach(owedAccounts) { owedCard(for: $0) }
                        }
                        .padding(.top, Spacing.s)
                    }
                    .padding(.horizontal, Spacing.screen)
                    .padding(.bottom, Spacing.l)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Account.self) { account in
                AccountDetailView(account: account)
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .newAccount: AccountEditor()
                case .edit(let account): AccountEditor(existing: account)
                case .transfer: TransactionEditor(presetKind: .transfer)
                case .menu: MenuView()
                case .giving: GivingBucketView()
                }
            }
            .confirmationDialog(L("Delete \(pendingDelete?.name ?? L("account"))?"),
                                isPresented: Binding(get: { pendingDelete != nil },
                                                     set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible) {
                Button(L("Delete account and its transactions"), role: .destructive) {
                    if let account = pendingDelete {
                        context.remove(account)
                        context.saveOrWarn()
                    }
                    pendingDelete = nil
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(deleteWarning)
            }
        }
    }

    /// Transfers go with the account, which changes the balance of the account on the other side. Say which ones.
    private var deleteWarning: String {
        let others = pendingDelete?.transferPartners ?? []
        let keepsExpenses = (pendingDelete?.incomingTransfers ?? []).contains { $0.kind == .expense && $0.movedMinor != 0 }
        let kept = keepsExpenses ? " " + L("Expenses you were getting some of back are kept, and count fully as your own spending.") : ""
        guard !others.isEmpty else {
            return L("All transactions in this account are deleted too. Tip: archive the account instead to keep its history.") + kept
        }
        let names = others.map(\.name).formatted(.list(type: .and).locale(LanguageSetting.shared.locale))
        return L("All transactions in this account are deleted too. That includes transfers to and from \(names), so the balance there changes as well. Tip: archive the account instead to keep its history.") + kept
    }

    // MARK: Parts

    private var topBar: some View {
        HStack {
            HamburgerMenu {
                Button("Add account", systemImage: "plus") { sheet = .newAccount }
                if accounts.contains(where: \.isArchived) {
                    Toggle(isOn: $showArchived) {
                        Label("Show archived", systemImage: "archivebox")
                    }
                }
                Divider()
                Button("Backup & data…", systemImage: "externaldrive") { sheet = .menu }
            }
            Spacer()
        }
        .padding(.horizontal, Spacing.xs)
    }

    private func tile(for account: Account) -> some View {
        NavigationLink(value: account) {
            AccountTile(account: account)
        }
        .buttonStyle(PressableStyle())
        .tileOutline(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        .contextMenu { menu(for: account) }
    }

    private func owedCard(for account: Account) -> some View {
        let year = Stats.year(containing: .now)
        let paidBack = account.allTransactions
            .filter { year.contains($0.date) }
            .reduce(0) { $0 + max(-$1.signedAmount(for: account), 0) }

        return NavigationLink(value: account) {
            OwedCard(account: account, balance: account.balanceMinor, paidBackThisYear: paidBack)
        }
        .buttonStyle(PressableStyle())
        .tileOutline(RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
        .contextMenu { menu(for: account) }
    }

    /// Hold an account to change it.
    @ViewBuilder
    private func menu(for account: Account) -> some View {
        Button(L("Edit"), systemImage: "pencil") { sheet = .edit(account) }
        Button(account.isArchived ? L("Unarchive") : L("Archive"), systemImage: "archivebox") {
            account.isArchived.toggle()
            context.saveOrWarn()
        }
        Button(L("Delete"), systemImage: "trash", role: .destructive) { pendingDelete = account }
    }

    private var emptyState: some View {
        VStack(spacing: Spacing.m) {
            Text("No accounts yet")
                .font(AppFont.body)
                .foregroundStyle(Theme.ink)
            Button {
                sheet = .newAccount
            } label: {
                IconTile(symbol: "plus", title: L("Add account"), tint: Theme.beige)
                    .frame(maxWidth: 140)
            }
            .buttonStyle(PressableStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xl)
    }

    /// "Gift bucket": what is in the giving bucket now (set aside minus given, all time).
    /// Tap to see the bucket's history.
    private var summary: some View {
        let bucket = Giving.summary(transactions)
        let thisYear = Giving.summary(transactions, in: Stats.year(containing: .now))

        return Button {
            sheet = .giving
        } label: {
            GiftBucketCard(left: bucket.left, setAsideThisYear: thisYear.setAside, givenThisYear: thisYear.given)
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Shows the gift bucket")
    }
}

/// An account as a tile, in the colour chosen for the account.
struct AccountTile: View {
    let account: Account
    var isSelected: Bool = false

    var body: some View {
        IconTile(symbol: account.symbol,
                 title: account.name,
                 subtitle: Money.format(account.balanceMinor, currency: account.currencyCode),
                 tint: Color(hex: account.colorHex),
                 foreground: Theme.inkOrWhite(on: account.colorHex),
                 dimmed: account.isArchived,
                 isSelected: isSelected)
    }
}

/// The accounts as rows of a `Picker`, in the same sections as on the Accounts screen.
struct AccountPickerRows: View {
    let accounts: [Account]

    var body: some View {
        ForEach(AccountGroup.allCases) { group in
            let items = accounts.filter { $0.type.group == group }
            if !items.isEmpty {
                Section(group.title) {
                    ForEach(items) { Text($0.name).tag($0 as Account?) }
                }
            }
        }
    }
}

/// Under a total: the accounts that aren't in it because of their currency (see `Account.counted`).
struct OtherCurrencyNote: View {
    let accounts: [Account]

    var body: some View {
        let names = accounts.map(\.name).formatted(.list(type: .and).locale(LanguageSetting.shared.locale))
        Text("Not counted, because the currency is different: \(names)")
            .font(.caption)
            .foregroundStyle(Theme.ink.opacity(0.55))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The sheets the Accounts screen can open.
enum AccountsSheet: Identifiable {
    case newAccount
    case edit(Account)
    case transfer
    case menu
    case giving

    var id: String {
        switch self {
        case .newAccount: return "new"
        case .edit(let account): return "edit-\(account.id)"
        case .transfer: return "transfer"
        case .menu: return "menu"
        case .giving: return "giving"
        }
    }
}

#Preview {
    AccountsView()
        .modelContainer(Persistence.preview)
}

// MARK: - Account detail

struct AccountDetailView: View {
    let account: Account

    /// Read in `body` so the page updates when a transaction is added or removed; `account` alone doesn't tell.
    @Query private var transactions: [MoneyTransaction]
    @Environment(\.modelContext) private var context
    @State private var editingAccount = false
    @State private var editingTransaction: MoneyTransaction?
    @State private var addingTransaction = false
    /// Hide transactions already ticked off, to see what is left to find on the statement.
    @State private var showUncheckedOnly = false
    /// Asks before ticking (true) or unticking (false) every transaction.
    @State private var confirmingMarkAll: Bool?
    @State private var gettingPaidBack = false

    private var currency: String { account.currencyCode }

    private func isChecked(_ t: MoneyTransaction) -> Bool { t.isChecked(in: account) }

    /// Ticks off everything on or before a day, e.g. up to the last statement you went through.
    private func checkAll(upTo date: Date) {
        let end = Calendar.current.startOfDay(for: date).addingTimeInterval(24 * 60 * 60)
        withAnimation(.snappy) {
            for t in account.allTransactions where t.date < end { t.setChecked(true, in: account) }
        }
        context.saveOrWarn()
    }

    /// Unticks everything on or after a day.
    private func uncheckAll(from date: Date) {
        let start = Calendar.current.startOfDay(for: date)
        withAnimation(.snappy) {
            for t in account.allTransactions where t.date >= start { t.setChecked(false, in: account) }
        }
        context.saveOrWarn()
    }

    private func toggle(_ t: MoneyTransaction) {
        withAnimation(.snappy) {
            t.setChecked(!isChecked(t), in: account)
        }
        context.saveOrWarn()
    }

    var body: some View {
        let _ = transactions.count
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text((account.isOwedToMe ? L("Others owe you") : account.type.title).uppercased())
                        .font(.caption)
                        .tracking(1)
                        .foregroundStyle(.secondary)
                    Text(Money.format(account.balanceMinor, currency: account.currencyCode, decimals: true))
                        .font(.system(size: 34, weight: .semibold))
                    if let limit = account.creditLimitMinor, account.type == .creditCard {
                        Text("Available: \(Money.format(limit + account.balanceMinor, currency: account.currencyCode)) of \(Money.format(limit, currency: account.currencyCode))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let rate = account.interestRate {
                        Text("Interest: \(rate, specifier: "%.2f") %")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }

            if account.isOwedToMe {
                waitingSection
            }

            let all = account.allTransactions
            let unchecked = all.filter { !isChecked($0) }

            // Money others owe you has no statement to check against.
            if !all.isEmpty && !account.isOwedToMe {
                checkingSection(all: all, unchecked: unchecked)
            }

            Section {
                let items = showUncheckedOnly && !account.isOwedToMe ? unchecked : all
                if all.isEmpty {
                    Text("No transactions yet").foregroundStyle(.secondary)
                } else if items.isEmpty {
                    Text("Everything is checked").foregroundStyle(.secondary)
                }
                ForEach(items) { t in
                    let checked = isChecked(t)
                    HStack(spacing: Spacing.xs) {
                        if !account.isOwedToMe {
                            CheckButton(isChecked: checked) { toggle(t) }
                        }
                        Button {
                            editingTransaction = t
                        } label: {
                            TransactionRow(transaction: t, perspective: account)
                        }
                        .buttonStyle(.plain)
                    }
                    .swipeActions(edge: .leading) {
                        if !account.isOwedToMe {
                            Button {
                                toggle(t)
                            } label: {
                                Label(checked ? L("Uncheck") : L("Check"), systemImage: checked ? "circle" : "checkmark.circle")
                            }
                            .tint(checked ? Theme.slateLight : Theme.incomeArc)
                        }
                    }
                    .contextMenu {
                        if !account.isOwedToMe {
                            Button(L("Check everything up to this date"), systemImage: "checkmark.circle") {
                                checkAll(upTo: t.date)
                            }
                            Button(L("Uncheck everything from this date"), systemImage: "circle") {
                                uncheckAll(from: t.date)
                            }
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Transactions")
                    Spacer()
                    if !all.isEmpty && !account.isOwedToMe {
                        transactionsMenu
                    }
                }
            }
        }
        .confirmationDialog(confirmingMarkAll == true ? L("Mark every transaction as checked?") : L("Mark every transaction as unchecked?"),
                            isPresented: Binding(get: { confirmingMarkAll != nil },
                                                 set: { if !$0 { confirmingMarkAll = nil } }),
                            titleVisibility: .visible) {
            Button(confirmingMarkAll == true ? L("Check all") : L("Uncheck all")) {
                let checked = confirmingMarkAll == true
                withAnimation {
                    for t in account.allTransactions { t.setChecked(checked, in: account) }
                }
                context.saveOrWarn()
                confirmingMarkAll = nil
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("This changes all \(account.allTransactions.count) transactions in \(account.name)."))
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(account.name)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Edit") { editingAccount = true }
                Button {
                    addingTransaction = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add transaction")
            }
        }
        .sheet(isPresented: $editingAccount) {
            AccountEditor(existing: account)
        }
        .opensTransaction($editingTransaction)
        .fullScreenCover(isPresented: $addingTransaction) {
            AddTransactionFlow(presetAccount: account)
        }
        .sheet(isPresented: $gettingPaidBack) { PaidBackView(account: account) }
    }

    // MARK: Getting paid back

    /// What you haven't got back yet, and the button for when you have.
    @ViewBuilder
    private var waitingSection: some View {
        let waiting = Owed.waiting(in: account)
        Section {
            if waiting.isEmpty {
                Text("Nobody owes you anything right now.").foregroundStyle(.secondary)
            } else {
                Button {
                    gettingPaidBack = true
                } label: {
                    Label("I got paid back", systemImage: "arrow.uturn.backward")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .listRowBackground(Theme.green)
                .foregroundStyle(Theme.ink)
                ForEach(waiting) { item in
                    Button { editingTransaction = item.transaction } label: { OwedItemRow(item: item, currency: currency) }
                        .buttonStyle(.plain)
                }
            }
        } header: {
            Text("Not paid back yet")
        } footer: {
            if waiting.isEmpty {
                Text("When you pay for someone else, tap “I get some of this back” under the price of the expense.")
            }
        }
    }

    // MARK: Checking against the statement

    /// The balance counting only checked transactions (compare it with the statement),
    /// and what is still unchecked.
    private func checkingSection(all: [MoneyTransaction], unchecked: [MoneyTransaction]) -> some View {
        let checkedBalance = account.openingBalanceMinor
            + all.filter { isChecked($0) }.reduce(0) { $0 + $1.signedAmount(for: account) }
        let uncheckedSum = unchecked.reduce(0) { $0 + $1.signedAmount(for: account) }

        return Section {
            HStack(alignment: .top, spacing: Spacing.m) {
                checkingStat(title: L("Checked balance"),
                             value: Money.format(checkedBalance, currency: currency, decimals: true))
                checkingStat(title: unchecked.isEmpty ? L("All checked") : L("\(unchecked.count) unchecked"),
                             value: unchecked.isEmpty ? "✓" : Money.format(uncheckedSum, currency: currency, decimals: true, showSign: true))
            }
            .padding(.vertical, 4)
        } footer: {
            Text("Tick off each transaction you find on your statement. The checked balance should then match the statement, and anything left unchecked is where a difference hides.")
        }
    }

    private func checkingStat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.caption)
                .tracking(1)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var transactionsMenu: some View {
        Menu {
            Toggle(isOn: $showUncheckedOnly.animation()) {
                Label("Unchecked only", systemImage: "circle")
            }
            Divider()
            Button("Mark all as checked", systemImage: "checkmark.circle") { confirmingMarkAll = true }
            Button("Mark all as unchecked", systemImage: "circle.dashed") { confirmingMarkAll = false }
        } label: {
            Image(systemName: showUncheckedOnly
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
                .font(.system(size: 20))
                .foregroundStyle(Theme.slate)
                .frame(minWidth: Size.tapTarget, minHeight: 32, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .textCase(nil)      // the section header would otherwise write the menu in capitals
        .accessibilityLabel("Checking options")
    }
}

/// A round tick box for marking a transaction as found on the statement.
struct CheckButton: View {
    let isChecked: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24))
                .foregroundStyle(isChecked ? Theme.incomeArc : Theme.ink.opacity(0.25))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 30, height: Size.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isChecked)
        .accessibilityLabel("Checked against statement")
        .accessibilityValue(isChecked ? "Checked" : "Not checked")
        .accessibilityAddTraits(.isToggle)
    }
}
