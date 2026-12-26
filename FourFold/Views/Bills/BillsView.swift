import SwiftUI
import SwiftData

/// Opens the add flow for a bill: set one up, change it, or pay it.
struct BillFlowRequest: Identifiable {
    let id = UUID()
    let purpose: AddTransactionFlow.Purpose
}

/// Recurring bills as a month calendar. Days with a bill are coloured by how they stand
/// (due, upcoming, paid); tap a day to see its bills, pay them, or change them. A paid one opens its payment.
/// Bills not paid yet are listed above the calendar, and those that skip the month shown at the bottom.
struct BillsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\RecurringBill.startDate), SortDescriptor(\RecurringBill.name)])
    private var bills: [RecurringBill]
    @Query private var transactions: [MoneyTransaction]
    @Query(sort: [SortDescriptor(\MoneyCategory.sortOrder), SortDescriptor(\MoneyCategory.name)])
    private var categories: [MoneyCategory]
    @Query private var accounts: [Account]

    /// Shows a Done button (when opened in a sheet of its own rather than from the menu).
    var showsDoneButton = false

    @State private var shownMonth: Date
    @State private var selectedDay: Date
    @State private var flow: BillFlowRequest?
    /// The payment of a paid bill, opened to see or change it.
    @State private var openedPayment: MoneyTransaction?
    @State private var deleting: RecurringBill?
    /// The due date whose price is being set, and the price as typed.
    @State private var pricing: PriceEdit?
    @State private var priceText = ""

    /// One bill's price for one due date, being set.
    struct PriceEdit: Identifiable {
        let bill: RecurringBill
        let due: Date
        var id: String { "\(bill.id.uuidString)-\(Bills.key(due))" }
    }

    private var calendar: Calendar { Calendar.current }

    /// - Parameter startDay: the day selected first (e.g. the oldest unpaid bill); today if nil.
    init(startDay: Date? = nil, showsDoneButton: Bool = false) {
        let day = Calendar.current.startOfDay(for: startDay ?? .now)
        _selectedDay = State(initialValue: day)
        _shownMonth = State(initialValue: Calendar.current.dateInterval(of: .month, for: day)?.start ?? day)
        self.showsDoneButton = showsDoneButton
    }

    var body: some View {
        let overdue = Bills.overdue(bills, transactions: transactions)

        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if bills.isEmpty {
                    emptyState
                }
                if !overdue.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        SectionHeader(text: L("Not paid yet"))
                        ForEach(overdue) { due in
                            row(due.bill, due: due.date, showsDate: true)
                        }
                    }
                }
                Card {
                    VStack(spacing: Spacing.m) {
                        BillCalendar(month: $shownMonth, selectedDay: $selectedDay, marks: marks(in: shownMonth))
                        if !bills.isEmpty {
                            Divider()
                            monthTotal
                        }
                    }
                }
                selectedDayList
                laterList
            }
            .padding(Spacing.screen)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Recurring bills")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    flow = BillFlowRequest(purpose: .newBill)
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add recurring bill")
            }
            if showsDoneButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .fullScreenCover(item: $flow) { request in
            AddTransactionFlow(purpose: request.purpose)
        }
        .sheet(item: $openedPayment) { payment in
            TransactionEditor(existing: payment)
        }
        .sheet(item: $pricing) { edit in
            MonthPriceSheet(edit: edit, text: $priceText,
                            currency: accounts.first { $0.id == edit.bill.accountID }?.currencyCode ?? "NOK",
                            onSave: savePrice,
                            onClear: {
                                edit.bill.setPlannedPrice(nil, for: edit.due)
                                try? context.save()
                                pricing = nil
                            })
        }
        .confirmationDialog(L("Delete \(deleting.map { $0.displayName(in: categories) } ?? L("bill"))?"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button(L("Delete bill"), role: .destructive) {
                if let deleting { context.delete(deleting) }
                try? context.save()
                deleting = nil
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("It won't be due any more. Payments you already added stay in your transactions."))
        }
    }

    // MARK: Parts

    private var emptyState: some View {
        VStack(spacing: Spacing.s) {
            Image(systemName: "calendar.badge.clock")
                .font(AppFont.icon(34, weight: .regular))
                .foregroundStyle(Theme.slate)
            Text("No recurring bills yet")
                .font(AppFont.title)
            Text("Add rent, subscriptions, salary, savings transfers and other things that come again and again. FourFold reminds you when one is due.")
                .font(AppFont.body)
                .foregroundStyle(Theme.ink.opacity(0.65))
                .multilineTextAlignment(.center)
            Button {
                flow = BillFlowRequest(purpose: .newBill)
            } label: {
                Text(L("Add a bill").uppercased())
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
        .padding(.vertical, Spacing.m)
    }

    /// What the bills of the month shown come to, and how much of it isn't paid yet.
    private var monthTotal: some View {
        let total = Bills.total(of: bills, inMonthOf: shownMonth, transactions: transactions)
        return VStack(spacing: Spacing.xs) {
            HStack(alignment: .top) {
                amount(L("Total in \(shownMonth.text(.dateTime.month(.wide)))"), total.totalMinor)
                amount(L("Left to pay"), total.leftMinor)
            }
            Group {
                if total.transfersMinor > 0 {
                    Text("Including \(Money.format(total.transfersMinor)) in transfers")
                }
                if total.withoutPrice > 0 {
                    Text(total.withoutPrice == 1 ? "1 bill has no price yet, so it isn't counted."
                                                 : "\(total.withoutPrice) bills have no price yet, so they aren't counted.")
                }
            }
            .font(.footnote)
            .foregroundStyle(Theme.ink.opacity(0.6))
            .multilineTextAlignment(.center)
        }
        .padding(.bottom, Spacing.xs)
    }

    private func amount(_ label: String, _ minor: Int) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.6))
            Text(Money.format(minor))
                .font(AppFont.title)
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var selectedDayList: some View {
        let dueHere = bills.filter { Bills.isDue($0, on: selectedDay) }
        return VStack(alignment: .leading, spacing: Spacing.s) {
            SectionHeader(text: selectedDay.heading(.dateTime.weekday(.wide).day().month(.wide)))
            if dueHere.isEmpty {
                Text("No bills on this day.")
                    .font(AppFont.body)
                    .foregroundStyle(Theme.ink.opacity(0.55))
            }
            ForEach(dueHere) { bill in
                row(bill, due: selectedDay, showsDate: false)
            }
        }
    }

    /// Bills with nothing due in the month shown (e.g. once a year), by when they come next.
    /// Without this you would have to find that month in the calendar to change one.
    @ViewBuilder
    private var laterList: some View {
        let later = bills
            .filter { Bills.dueDates(of: $0, inMonthOf: shownMonth).isEmpty }
            .compactMap { bill in Bills.nextDueDate(of: bill, from: shownMonth).map { Bills.Due(bill: bill, date: $0) } }
            .sorted { $0.date < $1.date }
        if !later.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                SectionHeader(text: L("Later"))
                ForEach(later) { due in
                    row(due.bill, due: due.date, showsDate: true)
                }
            }
        }
    }

    /// "14 December", with the year when it isn't this one.
    private func dueText(_ due: Date) -> String {
        calendar.isDate(due, equalTo: .now, toGranularity: .year)
            ? due.text(.dateTime.day().month(.wide)) : due.text(.dateTime.day().month(.wide).year())
    }

    /// One bill on one due date: name, category and account, price, how it stands, and a PAY button.
    private func row(_ bill: RecurringBill, due: Date, showsDate: Bool) -> some View {
        let status = Bills.status(of: bill, due: due, transactions: transactions)
        let first = bill.categories(in: categories).first
        let account = accounts.first { $0.id == bill.accountID }
        let paid = status == .paid
        // None when it was only marked as paid.
        let payment = paid ? Bills.payment(of: bill, due: due, in: transactions) : nil
        // A transfer shows its route ("Everyday → Savings") instead of a category and account.
        let subtitle = [showsDate ? L("Due \(dueText(due))") : nil,
                        bill.isTransfer ? nil : bill.categoryTitle(in: categories),
                        bill.isTransfer ? bill.transferRoute(in: accounts) : account?.name]
            .compactMap { $0 }
            .joined(separator: " · ")

        return HStack(spacing: Spacing.s) {
            SymbolBadge(symbol: bill.isTransfer ? "arrow.left.arrow.right"
                                : bill.parts.count > 1 ? "square.split.2x2.fill" : (first?.symbol ?? "repeat"),
                        colorHex: bill.isTransfer ? "8A9EA8" : (first?.colorHex ?? Theme.beigeHex), size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(bill.displayName(in: categories))
                    .font(AppFont.body)
                    .lineLimit(1)
                Group {
                    Text(subtitle)
                    if bill.frequency != .monthly {
                        Text(bill.frequency.title)
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.55))
                .lineLimit(1)
            }
            Spacer(minLength: Spacing.xs)
            VStack(alignment: .trailing, spacing: 4) {
                priceView(bill, due: due, paid: paid, currency: account?.currencyCode ?? "NOK")
                if paid {
                    Label("Paid", systemImage: "checkmark")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.okText)
                } else {
                    Button {
                        flow = BillFlowRequest(purpose: .payBill(bill, due: due))
                    } label: {
                        Text(payTitle(bill).uppercased())
                            .font(AppFont.caption)
                            .tracking(Tracking.caps)
                            .foregroundStyle(Theme.ink)
                            .frame(minWidth: 64, minHeight: 30)
                            .background(status == .due ? Theme.pink : Theme.beige, in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(bill.kind == .income ? "Add this income"
                                        : bill.isTransfer ? "Add this transfer" : "Pay this bill")
                }
            }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .background(.white, in: RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous))
        .overlay(alignment: .leading) {
            if status == .due {
                // A thin warning stripe on overdue bills.
                UnevenRoundedRectangle(topLeadingRadius: Radius.box - 4, bottomLeadingRadius: Radius.box - 4)
                    .fill(Theme.warningText)
                    .frame(width: 4)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous))
        .onTapGesture {
            if let payment {
                openedPayment = payment
            } else {
                flow = BillFlowRequest(purpose: .editBill(bill))
            }
        }
        .contextMenu {
            Button(L("Change bill"), systemImage: "pencil") {
                flow = BillFlowRequest(purpose: .editBill(bill))
            }
            if !paid {
                Button(L("Set price for \(bill.priceDateText(due))…"), systemImage: "number") {
                    startPricing(bill, due: due)
                }
            }
            if bill.isMarkedPaid(due) {
                Button(L("Mark as not paid"), systemImage: "arrow.uturn.backward") {
                    bill.setMarkedPaid(false, due)
                    try? context.save()
                }
            } else if !paid {
                Button(L("Mark as paid (without adding it)"), systemImage: "checkmark.circle") {
                    bill.setMarkedPaid(true, due)
                    try? context.save()
                }
            }
            Button(L("Delete bill"), systemImage: "trash", role: .destructive) {
                deleting = bill
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(payment != nil ? "Tap to see the payment. Touch and hold for more."
                           : "Tap to change the bill. Touch and hold for more.")
    }

    /// The price on this due date. Paid: what was paid. Not paid: the planned price, tap to change it;
    /// a varying price with nothing planned shows SET PRICE.
    @ViewBuilder
    private func priceView(_ bill: RecurringBill, due: Date, paid: Bool, currency: String) -> some View {
        let paidAmount = Bills.payment(of: bill, due: due, in: transactions)?.amountMinor
        if paid {
            Text(paidAmount.map { signed($0, bill, currency) } ?? bill.price(for: due).map { signed($0, bill, currency) } ?? "")
                .font(AppFont.body)
                .monospacedDigit()
                .lineLimit(1)
        } else {
            Button { startPricing(bill, due: due) } label: {
                if let price = bill.price(for: due) {
                    HStack(spacing: 4) {
                        Text(signed(price, bill, currency))
                            .monospacedDigit()
                        if bill.plannedPrice(for: due) != nil {
                            // This due date has its own price.
                            Image(systemName: "pencil")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.ink.opacity(0.45))
                        }
                    }
                    .font(AppFont.body)
                    .lineLimit(1)
                } else {
                    Text("Set price")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.slate)
                        .underline()
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Set the price for \(bill.priceDateText(due))")
        }
    }

    /// "- kr 79" for expenses, "+ kr 30 000" for income, "kr 3 000" for transfers (money only moves).
    private func signed(_ amount: Int, _ bill: RecurringBill, _ currency: String) -> String {
        let text = Money.format(amount, currency: currency)
        switch bill.kind {
        case .income: return "+ \(text)"
        case .transfer: return text
        case .expense: return Money.format(-amount, currency: currency, showSign: true)
        }
    }

    /// PAY for expenses, ADD for income, MOVE for transfers.
    private func payTitle(_ bill: RecurringBill) -> String {
        switch bill.kind {
        case .income: return L("Add")
        case .transfer: return L("Move")
        case .expense: return L("Pay")
        }
    }

    private func startPricing(_ bill: RecurringBill, due: Date) {
        priceText = bill.price(for: due).map { Money.editableString($0) } ?? ""
        pricing = PriceEdit(bill: bill, due: due)
    }

    private func savePrice() {
        guard let pricing else { return }
        let trimmed = priceText.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            pricing.bill.setPlannedPrice(nil, for: pricing.due)
        } else if let value = Money.parse(trimmed), value > 0 {
            // The usual price needs no month of its own.
            pricing.bill.setPlannedPrice(value == pricing.bill.amountMinor ? nil : value, for: pricing.due)
        }
        try? context.save()
        self.pricing = nil
    }

    /// How each day of the month stands: the most urgent of its bills.
    private func marks(in month: Date) -> [String: BillCalendar.Mark] {
        var result: [String: BillCalendar.Mark] = [:]
        for bill in bills {
            for due in Bills.dueDates(of: bill, inMonthOf: month) {
                let mark: BillCalendar.Mark
                switch Bills.status(of: bill, due: due, transactions: transactions) {
                case .due: mark = .due
                case .upcoming, .untracked: mark = .upcoming
                case .paid: mark = .paid
                }
                let key = Bills.key(due)
                var combined = result[key] ?? mark
                combined.count = (result[key]?.count ?? 0) + 1
                combined.state = max(combined.state, mark.state)
                result[key] = combined
            }
        }
        return result
    }
}

// MARK: - Calendar

/// A month of days, Monday (or the region's first weekday) first. Days with bills are filled in:
/// pink when one is due and not paid, beige when coming up, green when paid.
struct BillCalendar: View {
    struct Mark {
        enum State: Int, Comparable {
            case paid, upcoming, due
            static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue }
        }
        var state: State
        var count = 1

        static let paid = Mark(state: .paid)
        static let upcoming = Mark(state: .upcoming)
        static let due = Mark(state: .due)
    }

    @Binding var month: Date
    @Binding var selectedDay: Date
    /// Keyed by `Bills.key(day)`.
    let marks: [String: Mark]
    /// The day of the month to select in every month you go to: the 31st becomes the 28th in February,
    /// and the 31st again in March. nil until the month is changed after tapping a day.
    @State private var dayToKeep: Int?

    private var calendar: Calendar { Calendar.current }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(spacing: Spacing.s) {
            HStack {
                Text(month.heading(.dateTime.month(.wide).year()))
                    .font(AppFont.body.weight(.semibold))
                Spacer()
                monthButton("chevron.left", label: L("Previous month"), by: -1)
                monthButton("chevron.right", label: L("Next month"), by: 1)
            }
            .padding(.horizontal, Spacing.xs)

            LazyVGrid(columns: columns, spacing: Spacing.xs) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.ink.opacity(0.35))
                }
                ForEach(0..<leadingBlanks, id: \.self) { _ in
                    Color.clear.frame(height: 44)
                }
                ForEach(days, id: \.self) { day in
                    dayCell(day)
                }
            }

            legend
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            changeMonth(by: value.translation.width < 0 ? 1 : -1)
        })
    }

    private func monthButton(_ symbol: String, label: String, by step: Int) -> some View {
        Button { changeMonth(by: step) } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.slate)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func changeMonth(by step: Int) {
        guard let next = calendar.date(byAdding: .month, value: step, to: month) else { return }
        let wanted = dayToKeep ?? calendar.component(.day, from: selectedDay)
        dayToKeep = wanted
        let lastDay = calendar.range(of: .day, in: .month, for: next)?.count ?? wanted
        withAnimation(.easeInOut(duration: 0.2)) {
            month = next
            selectedDay = calendar.date(byAdding: .day, value: min(wanted, lastDay) - 1, to: next) ?? next
        }
    }

    private var weekdaySymbols: [String] {
        let symbols = LanguageSetting.shared.calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var leadingBlanks: Int {
        let weekday = calendar.component(.weekday, from: month)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    private var days: [Date] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    private func dayCell(_ day: Date) -> some View {
        let mark = marks[Bills.key(day)]
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
        let isToday = calendar.isDateInToday(day)
        let fill: Color = {
            if isSelected { return Theme.slate }
            switch mark?.state {
            case .due: return Theme.pink
            case .upcoming: return Theme.beige
            case .paid: return Theme.green
            case nil: return .clear
            }
        }()

        return Button {
            selectedDay = day
            dayToKeep = nil
        } label: {
            ZStack {
                Circle()
                    .fill(fill)
                    .frame(width: 40, height: 40)
                if isSelected, let mark {
                    // Keep the day's colour visible around the selection.
                    Circle()
                        .strokeBorder(color(for: mark.state), lineWidth: 3)
                        .frame(width: 46, height: 46)
                }
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 17, weight: isToday || mark != nil ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .white : Theme.ink)
                    .underline(isToday && !isSelected)
                if let mark, mark.count > 1 {
                    Text("\(mark.count)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(Theme.ink, in: Circle())
                        .offset(x: 15, y: -15)
                }
            }
            .frame(height: 46)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText(day, mark: mark))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func color(for state: Mark.State) -> Color {
        switch state {
        case .due: return Theme.pink
        case .upcoming: return Theme.beige
        case .paid: return Theme.green
        }
    }

    private func accessibilityText(_ day: Date, mark: Mark?) -> String {
        let date = day.text(.dateTime.day().month(.wide))
        guard let mark else { return date }
        let bills = mark.count == 1 ? L("1 bill") : L("\(mark.count) bills")
        switch mark.state {
        case .due: return L("\(date), \(bills), not paid")
        case .upcoming: return L("\(date), \(bills) coming up")
        case .paid: return L("\(date), \(bills), paid")
        }
    }

    private var legend: some View {
        HStack(spacing: Spacing.m) {
            LegendItem(color: Theme.pink, text: L("Due"))
            LegendItem(color: Theme.beige, text: L("Coming up"))
            LegendItem(color: Theme.green, text: L("Paid"))
        }
        .font(.footnote)
        .foregroundStyle(Theme.ink.opacity(0.6))
        .padding(.top, Spacing.xxs)
    }
}

// MARK: - Home warning

/// "⚠ YOU HAVE 4 BILLS DUE!" on the home screen; tap to see them.
struct BillsDueBanner: View {
    let count: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(AppFont.icon(22))
                Text(count == 1 ? "You have 1 bill due!" : "You have \(count) bills due!")
                    .font(.system(size: 16, weight: .bold))
                    .tracking(Tracking.caps * 0.5)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .opacity(0.5)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Spacing.l)
            .frame(maxWidth: .infinity, minHeight: Size.statBoxHeight)
            .background(Theme.warningBox, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Shows the bills that are not paid yet")
    }
}

#Preview {
    NavigationStack {
        BillsView()
    }
    .modelContainer(Persistence.preview)
}

private extension RecurringBill {
    /// What a price for one due date is called: "December", or "14 December" when it can come more than once a month.
    func priceDateText(_ due: Date) -> String {
        frequency.isWithinMonth ? due.text(.dateTime.day().month(.wide)) : due.text(.dateTime.month(.wide))
    }
}

/// Setting a bill's price for one due date, typed on the calculator.
struct MonthPriceSheet: View {
    let edit: BillsView.PriceEdit
    @Binding var text: String
    let currency: String
    let onSave: () -> Void
    let onClear: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var focused = true

    private var bill: RecurringBill { edit.bill }

    var body: some View {
        VStack(spacing: Spacing.m) {
            HStack {
                Button("Cancel") { dismiss() }
                    .foregroundStyle(Theme.slate)
                Spacer()
                Button("Save", action: onSave)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.slate)
            }
            VStack(spacing: Spacing.xxs) {
                Text("Price for \(bill.frequency.isWithinMonth ? edit.due.text(.dateTime.day().month(.wide).year()) : edit.due.text(.dateTime.month(.wide).year()))")
                    .font(AppFont.title)
                Text(bill.hasFixedPrice
                     ? "A different price just this once. The usual price is \(Money.format(bill.amountMinor ?? 0, currency: currency))."
                     : "What you expect to pay this time. You can still change it when you pay.")
                    .font(AppFont.body)
                    .foregroundStyle(Theme.ink.opacity(0.65))
                    .multilineTextAlignment(.center)
            }
            AmountField(text: $text, currencySymbol: Money.symbol(for: currency), focused: $focused)
                .padding(.top, Spacing.xs)
            if bill.plannedPrice(for: edit.due) != nil {
                Button(bill.hasFixedPrice ? "Use the usual price" : "Clear price", role: .destructive, action: onClear)
                    .font(AppFont.body)
                    .foregroundStyle(Theme.warningText)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.ink)
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.visible)
    }
}
