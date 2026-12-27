import SwiftUI
import SwiftData

/// Work time tracking: your shifts as a month calendar, and what you earned. Tap a day to see its shifts, and one
/// of the shift types at the top to add one there. Tap what you earned in the month to add it as an income.
/// The first time, you set up what you are paid.
struct WorkTimeView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: \WorkShift.start) private var shifts: [WorkShift]
    @Query(sort: ShiftType.inOrder) private var types: [ShiftType]
    @Query private var pays: [WorkPay]
    @SortedCategories() private var categories: [MoneyCategory]

    @State private var shownMonth: Date
    @State private var selectedDay: Date
    @State private var page: Page?
    @State private var openFlow: OpenFlow?
    @State private var deletingShift: WorkShift?
    @State private var deletingType: ShiftType?

    /// What can be opened on top of the calendar.
    private enum Page: Identifiable {
        case pay
        case newType
        case type(ShiftType)

        var id: String {
            switch self {
            case .pay: return "pay"
            case .newType: return "newType"
            case .type(let type): return type.id.uuidString
            }
        }
    }

    /// What is open over the page: a new shift of a type, a saved one, or the month's pay as a new income.
    private enum OpenFlow: Identifiable {
        case new(ShiftType)
        case saved(WorkShift)
        case salary(amountMinor: Int, month: Date)

        var id: String {
            switch self {
            case .new(let type): return type.id.uuidString
            case .saved(let shift): return shift.id.uuidString
            case .salary: return "salary"
            }
        }
    }

    init() {
        let today = Calendar.current.startOfDay(for: .now)
        _selectedDay = State(initialValue: today)
        _shownMonth = State(initialValue: Calendar.current.dateInterval(of: .month, for: today)?.start ?? today)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if pays.isEmpty {
                    EmptyState(symbol: "clock", title: L("What do you earn?"),
                               text: L("Fill in your hourly pay, closing addition and overtime once. Then you only add the hours, and FourFold works out what you earn for each shift."),
                               buttonTitle: L("Set up my pay")) {
                        page = .pay
                    }
                } else {
                    newShiftTiles
                    Card {
                        VStack(spacing: Spacing.m) {
                            calendar
                            Divider()
                            monthTotal
                        }
                    }
                    selectedDayList
                }
            }
            .padding(Spacing.screen)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Work time tracking")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !pays.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button { page = .pay } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("My pay")
                }
            }
        }
        .sheet(item: $page) { page in
            switch page {
            case .pay: WorkPayEditor(existing: pays.first)
            case .newType: ShiftTypeEditor(usual: pays.first?.rates ?? PayRates())
            case .type(let type): ShiftTypeEditor(existing: type, usual: pays.first?.rates ?? PayRates())
            }
        }
        .fullScreenCover(item: $openFlow) { open in
            switch open {
            case .new(let type):
                if let pay = pays.first {
                    ShiftFlow(type: type, day: selectedDay, pay: pay, types: types, shifts: shifts, onSave: show)
                }
            case .saved(let shift):
                if let pay = pays.first {
                    ShiftFlow(shift: shift, pay: pay, types: types, onSave: show)
                }
            case .salary(let amountMinor, let month):
                AddTransactionFlow(incomeMinor: amountMinor, date: WorkTime.payday(forMonthOf: month),
                                   category: SeedData.category("Salary", .income, in: categories))
            }
        }
        .confirmationDialog(L("Delete this shift?"),
                            isPresented: Binding(get: { deletingShift != nil }, set: { if !$0 { deletingShift = nil } }),
                            titleVisibility: .visible) {
            Button(L("Delete shift"), role: .destructive) {
                if let deletingShift { context.delete(deletingShift) }
                context.saveOrWarn()
                deletingShift = nil
            }
            Button(L("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("Delete \(deletingType?.name ?? "")?"),
                            isPresented: Binding(get: { deletingType != nil }, set: { if !$0 { deletingType = nil } }),
                            titleVisibility: .visible) {
            Button(L("Delete shift type"), role: .destructive) {
                if let deletingType { context.delete(deletingType) }
                context.saveOrWarn()
                deletingType = nil
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Shifts you have already added stay, with the same pay."))
        }
    }

    /// Goes to the day of a shift that was just saved, as its date can be changed while adding it.
    private func show(_ day: Date) {
        selectedDay = Calendar.current.startOfDay(for: day)
        shownMonth = Calendar.current.dateInterval(of: .month, for: day)?.start ?? shownMonth
    }

    // MARK: Calendar

    private var calendar: some View {
        let inMonth = WorkTime.shifts(shifts, inMonthOf: shownMonth)
        let byDay = Dictionary(grouping: inMonth) { Calendar.current.startOfDay(for: $0.start) }
        return MonthCalendar(month: $shownMonth, selectedDay: $selectedDay) { day in
            byDay[Calendar.current.startOfDay(for: day)].map { mark($0, on: day) }
        } legend: {
            legend(of: inMonth)
        }
    }

    /// A day has the colour of its first shift.
    private func mark(_ shifts: [WorkShift], on day: Date) -> MonthCalendarMark {
        let hex = shifts.first?.type(in: types)?.colorHex ?? Theme.beigeHex
        let date = day.text(.dateTime.day().month(.wide))
        let names = shifts.map { WorkTime.name(of: $0, types: types) }.joined(separator: ", ")
        return MonthCalendarMark(color: Color(hex: hex), textColor: Theme.inkOrWhite(on: hex), count: shifts.count,
                                 accessibilityText: "\(date), \(names)")
    }

    /// The kinds of shifts in the month. With many of them, you scroll sideways.
    private func legend(of shifts: [WorkShift]) -> some View {
        let used = types.filter { type in shifts.contains { $0.typeID == type.id } }
        let hasOthers = shifts.contains { $0.type(in: types) == nil }
        let items = HStack(spacing: Spacing.m) {
            ForEach(used) { LegendItem(color: Color(hex: $0.colorHex), text: $0.name) }
            if hasOthers { LegendItem(color: Theme.beige, text: L("Shift")) }
        }
        .lineLimit(1)
        return ViewThatFits(in: .horizontal) {
            items
            ScrollView(.horizontal, showsIndicators: false) { items }
        }
    }

    /// Tap it to add the month's pay as an income.
    @ViewBuilder
    private var monthTotal: some View {
        let pay = WorkTime.shifts(shifts, inMonthOf: shownMonth).map(\.pay)
        let earned = pay.reduce(0) { $0 + $1.totalMinor }
        if earned > 0 {
            Button { openFlow = .salary(amountMinor: earned, month: shownMonth) } label: {
                HStack(spacing: Spacing.xs) {
                    totals(of: pay, earned: earned)
                    Image(systemName: "chevron.right")
                        .font(AppFont.icon(13, weight: .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.3))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Add it as an income")
        } else {
            totals(of: pay, earned: earned)
        }
    }

    private func totals(of pay: [ShiftPay], earned: Int) -> some View {
        let overtime = pay.reduce(0) { $0 + $1.overtimeMinutes }
        return VStack(spacing: Spacing.xs) {
            HStack(alignment: .top) {
                SmallTotal(label: L("Earned in \(shownMonth.text(.dateTime.month(.wide)))"), value: WorkTime.money(earned))
                SmallTotal(label: L("Hours worked"), value: WorkTime.text(minutes: pay.reduce(0) { $0 + $1.minutes }))
            }
            if overtime > 0 {
                Text("Including \(WorkTime.text(minutes: overtime)) of overtime")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
        }
        .padding(.bottom, Spacing.xs)
    }

    // MARK: The day

    private var selectedDayList: some View {
        let here = WorkTime.shifts(shifts, on: selectedDay)
        return VStack(alignment: .leading, spacing: Spacing.s) {
            SectionHeader(text: selectedDay.heading(.dateTime.weekday(.wide).day().month(.wide)))
            if here.isEmpty {
                Text("No shifts on this day.")
                    .font(AppFont.body)
                    .foregroundStyle(Theme.ink.opacity(0.55))
            }
            ForEach(here) { row($0) }
        }
    }

    private func row(_ shift: WorkShift) -> some View {
        let pay = shift.pay
        let type = shift.type(in: types)
        let extras = [pay.overtimeMinutes > 0 ? L("\(WorkTime.text(minutes: pay.overtimeMinutes)) overtime") : nil,
                      shift.hasClosing ? L("closing") : nil]
            .compactMap { $0 }
            .joined(separator: " · ")

        return Button { openFlow = .saved(shift) } label: {
            HStack(spacing: Spacing.s) {
                SymbolBadge(symbol: WorkTime.symbol(for: type, hasClosing: shift.hasClosing),
                            colorHex: type?.colorHex ?? Theme.beigeHex, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(WorkTime.name(of: shift, types: types))
                        .font(AppFont.body)
                        .lineLimit(1)
                    Group {
                        Text(verbatim: "\(WorkTime.text(from: shift.start, to: shift.end)) · \(WorkTime.text(minutes: pay.minutes))")
                        if !extras.isEmpty { Text(extras) }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.ink.opacity(0.55))
                    .multilineTextAlignment(.leading)
                }
                Spacer(minLength: Spacing.xs)
                Text(WorkTime.money(pay.totalMinor))
                    .font(AppFont.body)
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .background(.white, in: RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous))
            .tileOutline(RoundedRectangle(cornerRadius: Radius.box - 4, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .contextMenu {
            Button(L("Change shift"), systemImage: "pencil") { openFlow = .saved(shift) }
            Button(L("Delete shift"), systemImage: "trash", role: .destructive) { deletingShift = shift }
        }
        .accessibilityHint("Tap to change the shift. Touch and hold for more.")
    }

    // MARK: New shift

    private var newShiftTiles: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            TileSection(title: L("New shift"), items: types, scrolls: true, onMove: { context.move($0, to: $1, in: types) }) { type in
                typeTile(type)
            } trailing: {
                Button { page = .newType } label: {
                    IconTile(symbol: "plus", title: L("New type"), tint: .white)
                }
                .buttonStyle(PressableStyle())
            }
            Text(types.isEmpty
                 ? "Make a type for each kind of shift you work, with its own pay and closing addition. Then you only add the hours."
                 : "Touch and hold a shift type to change or delete it, or drag it to move it.")
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.6))
        }
    }

    private func typeTile(_ type: ShiftType) -> some View {
        let hourly = pays.first?.rates(for: type).hourlyMinor ?? 0
        return Button { openFlow = .new(type) } label: {
            ShiftTypeTile(type: type, hourlyMinor: hourly)
                .tileOutline(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .contextMenu {
            Button(L("Change shift type"), systemImage: "pencil") { page = .type(type) }
            Button(L("Delete shift type"), systemImage: "trash", role: .destructive) { deletingType = type }
        }
    }
}

#Preview {
    NavigationStack {
        WorkTimeView()
    }
    .modelContainer(Persistence.preview)
}
