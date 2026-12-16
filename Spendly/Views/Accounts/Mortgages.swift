import SwiftUI
import SwiftData
import Charts

// Mortgages: a loan account and the category its interest goes in, shown together.
// Set up from the Accounts menu ("Set mortgage group…"), looked at in "Show mortgages…".

// MARK: - Editor

/// Pick the loan account and the interest category that make up a mortgage, and name it.
struct MortgageGroupEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.name)])
    private var accounts: [Account]
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]

    var existing: MortgageGroup? = nil

    @State private var name = ""
    @State private var accountID: UUID?
    @State private var categoryID: UUID?
    /// Income categories that count against the mortgage (e.g. rent received).
    @State private var incomeIDs: Set<UUID> = []
    @State private var didLoad = false
    @State private var confirmingDelete = false

    /// Credit cards and loans.
    private var creditAccounts: [Account] {
        accounts.filter { $0.type.group == .credit && (!$0.isArchived || $0.id == accountID) }
    }

    /// Expense categories, each top-level one followed by its sub-categories.
    private var expenseCategories: [MoneyCategory] {
        let usable = categories.filter { $0.kind == .expense && (!$0.isArchived || $0.id == categoryID) }
        return usable.filter { $0.parent == nil }.flatMap { parent in
            [parent] + usable.filter { $0.parent?.id == parent.id }
        }
    }

    /// Income categories, each top-level one followed by its sub-categories.
    private var incomeCategories: [MoneyCategory] {
        let usable = categories.filter { $0.kind == .income && (!$0.isArchived || incomeIDs.contains($0.id)) }
        return usable.filter { $0.parent == nil }.flatMap { parent in
            [parent] + usable.filter { $0.parent?.id == parent.id }
        }
    }

    private var canSave: Bool { accountID != nil && categoryID != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. House mortgage", text: $name)
                }

                Section {
                    Picker("Loan account", selection: $accountID) {
                        Text("Choose…").tag(nil as UUID?)
                        ForEach(creditAccounts) { account in
                            Text(account.name).tag(account.id as UUID?)
                        }
                    }
                } footer: {
                    Text(creditAccounts.isEmpty
                         ? "Add the loan as a credit account first (Add account → Loan)."
                         : "Money moved into this account counts as paying the loan back.")
                }

                Section {
                    Picker("Interest category", selection: $categoryID) {
                        Text("Choose…").tag(nil as UUID?)
                        ForEach(expenseCategories) { category in
                            Text(category.parent == nil ? category.name : "    \(category.name)")
                                .tag(category.id as UUID?)
                        }
                    }
                } footer: {
                    Text("Everything spent in this category counts as the interest (\"renter\") on the loan.")
                }

                Section {
                    ForEach(incomeCategories) { category in
                        let parentChosen = category.parent.map { incomeIDs.contains($0.id) } ?? false
                        Button {
                            if incomeIDs.contains(category.id) { incomeIDs.remove(category.id) }
                            else { incomeIDs.insert(category.id) }
                        } label: {
                            HStack(spacing: Spacing.s) {
                                SymbolBadge(symbol: category.symbol, colorHex: category.colorHex, size: 28)
                                Text(category.name)
                                    .foregroundStyle(Theme.ink.opacity(parentChosen ? 0.4 : 1))
                                Spacer()
                                if incomeIDs.contains(category.id) || parentChosen {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Theme.slate)
                                }
                            }
                            .padding(.leading, category.parent == nil ? 0 : Spacing.l)
                        }
                        .disabled(parentChosen)
                    }
                } header: {
                    Text("Income from the home (optional)")
                } footer: {
                    Text("For example rent while you let the place out. This income counts against the interest, so you see what the home really cost (net). Choosing a category includes its sub-categories.")
                }

                if existing != nil {
                    Section {
                        Button("Delete mortgage group", role: .destructive) { confirmingDelete = true }
                    } footer: {
                        Text("The account, the category and their transactions are kept.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(existing == nil ? "Set mortgage group" : "Change mortgage group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                }
            }
            .confirmationDialog("Delete \(existing?.name ?? "mortgage group")?", isPresented: $confirmingDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let existing { context.delete(existing) }
                    try? context.save()
                    dismiss()
                }
            }
            .onAppear(perform: load)
            .onChange(of: accountID) { old, new in
                // Name it after the loan unless a name was typed.
                let oldName = accounts.first { $0.id == old }?.name ?? ""
                if name.isEmpty || name == oldName {
                    name = accounts.first { $0.id == new }?.name ?? ""
                }
            }
        }
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if let existing {
            name = existing.name
            accountID = existing.accountID
            categoryID = existing.categoryID
            incomeIDs = existing.incomeCategoryIDs
        }
    }

    private func save() {
        guard let accountID, let categoryID else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? (accounts.first { $0.id == accountID }?.name ?? "Mortgage") : trimmed
        if let existing {
            existing.name = finalName
            existing.accountID = accountID
            existing.categoryID = categoryID
            existing.incomeCategoryIDs = incomeIDs
        } else {
            let group = MortgageGroup(name: finalName, accountID: accountID, categoryID: categoryID)
            group.incomeCategoryIDs = incomeIDs
            context.insert(group)
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - My mortgages

/// The saved mortgage groups; tap one to see its graphs.
struct MortgagesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @Query(sort: \MortgageGroup.createdAt) private var groups: [MortgageGroup]
    @Query private var accounts: [Account]
    @Query private var categories: [MoneyCategory]
    @Query private var transactions: [MoneyTransaction]

    @State private var editing: MortgageEditRequest?
    /// The open mortgage page, if any.
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: Spacing.s) {
                    if groups.isEmpty {
                        emptyState
                    }
                    ForEach(groups) { group in
                        NavigationLink(value: group.id) {
                            row(group)
                        }
                        .buttonStyle(PressableStyle())
                        .contextMenu {
                            Button("Change", systemImage: "pencil") { editing = MortgageEditRequest(group: group) }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                context.delete(group)
                                try? context.save()
                            }
                        }
                    }
                }
                .padding(Spacing.screen)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("My mortgages")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let group = groups.first(where: { $0.id == id }) {
                    MortgageDetailView(group: group)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = MortgageEditRequest(group: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Set mortgage group")
                }
            }
            .sheet(item: $editing) { request in
                MortgageGroupEditor(existing: request.group)
            }
            .onChange(of: groups.map(\.id)) { _, ids in
                // A mortgage deleted from its own page goes back to the list.
                path.removeAll { !ids.contains($0) }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: Spacing.s) {
            Image(systemName: "house")
                .font(AppFont.icon(34, weight: .regular))
                .foregroundStyle(Theme.slate)
            Text("No mortgages yet")
                .font(AppFont.title)
            Text("Put a loan account and its interest category together to follow how the loan is paid back and what the interest costs.")
                .font(AppFont.body)
                .foregroundStyle(Theme.ink.opacity(0.65))
                .multilineTextAlignment(.center)
            Button {
                editing = MortgageEditRequest(group: nil)
            } label: {
                Text("Set mortgage group".uppercased())
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Spacing.l)
                    .frame(height: 44)
                    .background(Theme.beige, in: Capsule())
            }
            .buttonStyle(PressableStyle())
            .padding(.top, Spacing.xs)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xl)
    }

    /// Name, account and category, what is owed, and how much has been paid off.
    private func row(_ group: MortgageGroup) -> some View {
        let account = group.account(in: accounts)
        let category = group.category(in: categories)
        let history = Mortgages.history(account: account, category: category,
                                        incomeCategoryIDs: group.incomeCategoryIDs, transactions: transactions)
        let currency = account?.currencyCode ?? "NOK"
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.name)
                    .font(AppFont.title)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(AppFont.icon(13, weight: .semibold))
                    .foregroundStyle(Theme.ink.opacity(0.35))
            }
            Text("\(account?.name ?? "No account") · \(category?.fullName ?? "No category")")
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.55))
                .lineLimit(1)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("OWED").font(AppFont.caption).tracking(Tracking.caps).foregroundStyle(Theme.ink.opacity(0.55))
                    Text(Money.format(history.debtNow, currency: currency)).font(AppFont.value).monospacedDigit()
                }
                Spacer()
                // With income from the home: what it cost after that income.
                let hasIncome = !group.incomeCategoryIDs.isEmpty
                let cost = hasIncome ? history.netCost : history.interest
                VStack(alignment: .trailing, spacing: 2) {
                    Text(hasIncome ? "NET COST" : "INTEREST PAID").font(AppFont.caption).tracking(Tracking.caps)
                        .foregroundStyle(Theme.ink.opacity(0.55))
                    Text(Money.format(cost, currency: currency)).font(AppFont.value).monospacedDigit()
                        .foregroundStyle(cost > 0 ? Theme.expenseText : Theme.okText)
                }
            }
            .padding(.top, Spacing.xxs)
        }
        .foregroundStyle(Theme.ink)
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
    }
}

/// Opens the editor for a new group (nil) or an existing one.
struct MortgageEditRequest: Identifiable {
    let id = UUID()
    let group: MortgageGroup?
}

// MARK: - One mortgage

/// A mortgage's graphs: what is owed, what was paid back and what the interest cost, month by month.
struct MortgageDetailView: View {
    let group: MortgageGroup

    @Query private var accounts: [Account]
    @Query private var categories: [MoneyCategory]
    @Query private var transactions: [MoneyTransaction]

    @State private var range: Range = .all
    @State private var editing: MortgageEditRequest?

    enum Range: String, CaseIterable, Identifiable {
        case year = "12 months"
        case all = "All"
        var id: String { rawValue }
    }

    private static let paidBack = "Paid back"
    private static let interest = "Interest"
    private static let income = "Income"
    private static let net = "Net cost"

    /// Income from the home is counted (some income categories are chosen).
    private var hasIncome: Bool { !group.incomeCategoryIDs.isEmpty }

    var body: some View {
        let account = group.account(in: accounts)
        let category = group.category(in: categories)
        let from = range == .year
            ? Calendar.current.date(byAdding: .month, value: -11, to: .now)
            : nil
        let history = Mortgages.history(account: account, category: category,
                                        incomeCategoryIDs: group.incomeCategoryIDs, transactions: transactions, from: from)
        let currency = account?.currencyCode ?? "NOK"

        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Text("\(account?.name ?? "No account") · \(category?.fullName ?? "No category")")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink.opacity(0.55))
                    .frame(maxWidth: .infinity)

                Picker("Period", selection: $range) {
                    ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                summary(history, currency: currency)

                if hasIncome {
                    chartCard(title: "Net cost", total: Money.format(history.netCost, currency: currency)) {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            netChart(history)
                            Text("Interest minus income from the home, each month. Above 0 the home cost you money; below 0 the income was more than the interest.")
                                .font(.caption)
                                .foregroundStyle(Theme.ink.opacity(0.55))
                        }
                    }
                }
                chartCard(title: "Owed", total: Money.format(history.debtNow, currency: currency)) {
                    debtChart(history)
                }
                chartCard(title: "Each month", total: nil) {
                    VStack(spacing: Spacing.s) {
                        monthlyChart(history)
                        legend(withNet: false)
                    }
                }
                chartCard(title: "Added up", total: nil) {
                    VStack(spacing: Spacing.s) {
                        cumulativeChart(history)
                        legend(withNet: hasIncome)
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(Spacing.screen)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Change") { editing = MortgageEditRequest(group: group) }
            }
        }
        .sheet(item: $editing) { request in
            MortgageGroupEditor(existing: request.group)
        }
    }

    // MARK: Parts

    /// OWED / PAID BACK / INTEREST, and how much of the loan has been paid off in the period.
    private func summary(_ history: MortgageHistory, currency: String) -> some View {
        VStack(spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                stat("Owed", Money.format(history.debtNow, currency: currency), tint: Theme.pink)
                stat("Paid back", Money.format(history.paidBack, currency: currency), tint: Theme.green)
                stat("Interest", Money.format(history.interest, currency: currency), tint: Theme.beige)
            }
            if hasIncome {
                // What the home really cost: the interest, minus what it brought in.
                HStack(spacing: Spacing.s) {
                    stat("Income", Money.format(history.income, currency: currency), tint: Theme.warningBox)
                    stat("Net cost", Money.format(history.netCost, currency: currency),
                         tint: history.netCost > 0 ? Theme.pink : Theme.green)
                }
            }
            if let share = history.paidOffShare {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    ProgressView(value: share)
                        .tint(Theme.incomeArc)
                    Text("\(share.formatted(.percent.precision(.fractionLength(0)))) paid off since \(history.months.first?.monthStart.formatted(.dateTime.month(.wide).year()) ?? "the start")")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(spacing: Spacing.xxs) {
            Text(label.uppercased())
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .foregroundStyle(Theme.ink.opacity(0.7))
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.s)
        .padding(.horizontal, Spacing.xs)
        .background(tint, in: RoundedRectangle(cornerRadius: Radius.box - 6, style: .continuous))
    }

    private func chartCard<Content: View>(title: String, total: String?,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased())
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                Spacer()
                if let total {
                    Text(total)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
            }
            content()
        }
        .padding(Spacing.m)
        .background(.white, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
    }

    private func legend(withNet: Bool) -> some View {
        HStack(spacing: 14) {
            LegendItem(color: Theme.incomeArc, text: Self.paidBack)
            LegendItem(color: Theme.expenseArc, text: Self.interest)
            if hasIncome {
                LegendItem(color: Theme.budgetChart, text: Self.income)
            }
            if withNet {
                HStack(spacing: 6) {
                    Rectangle().fill(Theme.slate).frame(width: 14, height: 2)
                    Text(Self.net)
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    /// Interest minus income for each month: pink above 0 (it cost you), green below (it paid).
    private func netChart(_ history: MortgageHistory) -> some View {
        Chart {
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Theme.ink.opacity(0.3))
            ForEach(history.months) { month in
                BarMark(x: .value("Month", month.monthStart, unit: .month),
                        y: .value("Net cost", Double(month.netCost) / 100))
                    .foregroundStyle(month.netCost > 0 ? Theme.expenseArc : Theme.incomeArc)
                    .cornerRadius(3)
            }
        }
        .chartXAxis { monthAxis(history) }
        .chartYAxis { amountAxis }
        .frame(height: 190)
        .accessibilityLabel("Net cost each month, \(Money.format(history.netCost)) in all")
    }

    /// What is owed at the end of each month: it should go down as the loan is paid back.
    private func debtChart(_ history: MortgageHistory) -> some View {
        Chart(history.months) { month in
            AreaMark(x: .value("Month", month.monthStart, unit: .month),
                     y: .value("Owed", Double(month.debt) / 100))
                .foregroundStyle(LinearGradient(colors: [Theme.slateLight.opacity(0.45), Theme.slateLight.opacity(0.05)],
                                                startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Month", month.monthStart, unit: .month),
                     y: .value("Owed", Double(month.debt) / 100))
                .foregroundStyle(Theme.slate)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .interpolationMethod(.monotone)
        }
        .chartXAxis { monthAxis(history) }
        .chartYAxis { amountAxis }
        .frame(height: 190)
        .accessibilityLabel("Owed at the end of each month")
    }

    /// Repayment and interest for each month, stacked: together what the loan cost that month.
    /// Income from the home hangs below 0, as money coming back.
    private func monthlyChart(_ history: MortgageHistory) -> some View {
        Chart {
            if hasIncome {
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(Theme.ink.opacity(0.3))
            }
            ForEach(history.months) { month in
                BarMark(x: .value("Month", month.monthStart, unit: .month),
                        y: .value("Amount", Double(month.paidBack) / 100))
                    .foregroundStyle(by: .value("Type", Self.paidBack))
                BarMark(x: .value("Month", month.monthStart, unit: .month),
                        y: .value("Amount", Double(month.interest) / 100))
                    .foregroundStyle(by: .value("Type", Self.interest))
                if hasIncome {
                    BarMark(x: .value("Month", month.monthStart, unit: .month),
                            y: .value("Amount", -Double(month.income) / 100))
                        .foregroundStyle(by: .value("Type", Self.income))
                }
            }
        }
        .chartForegroundStyleScale([Self.paidBack: Theme.incomeArc, Self.interest: Theme.expenseArc,
                                    Self.income: Theme.budgetChart])
        .chartLegend(.hidden)
        .chartXAxis { monthAxis(history) }
        .chartYAxis { amountAxis }
        .frame(height: 190)
        .accessibilityLabel("Paid back and interest each month")
    }

    /// Paid back and interest added up over the period.
    private func cumulativeChart(_ history: MortgageHistory) -> some View {
        Chart {
            ForEach(history.months) { month in
                LineMark(x: .value("Month", month.monthStart, unit: .month),
                         y: .value("Amount", Double(month.paidBackSoFar) / 100))
                    .foregroundStyle(by: .value("Type", Self.paidBack))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Month", month.monthStart, unit: .month),
                         y: .value("Amount", Double(month.interestSoFar) / 100))
                    .foregroundStyle(by: .value("Type", Self.interest))
                    .interpolationMethod(.monotone)
                if hasIncome {
                    LineMark(x: .value("Month", month.monthStart, unit: .month),
                             y: .value("Amount", Double(month.incomeSoFar) / 100))
                        .foregroundStyle(by: .value("Type", Self.income))
                        .interpolationMethod(.monotone)
                    // What the home has cost so far, after the income: dashed.
                    LineMark(x: .value("Month", month.monthStart, unit: .month),
                             y: .value("Amount", Double(month.netCostSoFar) / 100))
                        .foregroundStyle(by: .value("Type", Self.net))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartForegroundStyleScale([Self.paidBack: Theme.incomeArc, Self.interest: Theme.expenseArc,
                                    Self.income: Theme.budgetChart, Self.net: Theme.slate])
        .chartLegend(.hidden)
        .chartXAxis { monthAxis(history) }
        .chartYAxis { amountAxis }
        .frame(height: 190)
        .accessibilityLabel("Paid back and interest added up")
    }

    /// Month letters for a year or so; years for longer.
    private func monthAxis(_ history: MortgageHistory) -> some AxisContent {
        let long = history.months.count > 15
        return AxisMarks(values: .stride(by: long ? .year : .month)) { value in
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(long ? date.formatted(.dateTime.year(.twoDigits)) : date.formatted(.dateTime.month(.narrow)))
                }
            }
        }
    }

    private var amountAxis: some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
            AxisGridLine()
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(Money.plain(number))
                }
            }
        }
    }
}
