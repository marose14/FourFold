import SwiftUI
import SwiftData

/// Adding a shift one step at a time, like an expense or income: start → end → summary → save.
/// The steps are the same pages to swipe between (`StepPager`), with the same buttons and dots under them.
///
/// It opens from a shift type, which decides the pay and whether you close. On the summary everything can be tapped
/// to change it: the times open their page again, where DONE keeps the change and BACK drops it.
///
/// A saved shift opens on the summary too, like a saved transaction. Then there are no steps to go through, and the
/// menu at the top deletes it.
struct ShiftFlow: View {
    private enum Step: Int, CaseIterable {
        case start, end, summary
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    /// The saved shift that is open. nil: a new one.
    private let existing: WorkShift?
    private let pay: WorkPay
    private let types: [ShiftType]
    /// Gets the day of the shift.
    private let onSave: (Date) -> Void
    /// 15 when times are rounded. A shift saved to the minute can still be changed to the minute.
    private let minuteStep: Int

    /// The page shown. While swiping it changes halfway, see `settledStep`.
    @State private var step: Step
    /// The page the flow last came to rest on.
    @State private var settledStep: Step
    /// Set while a time is changed from the summary: what the times were before.
    @State private var before: (start: Date, end: Date)?
    /// nil: a saved shift without a type, or whose type is deleted.
    @State private var type: ShiftType?
    @State private var day: Date
    @State private var start: Date
    @State private var end: Date
    @State private var hasClosing: Bool
    /// A saved shift keeps its rates, unless you choose another type or ask for today's.
    @State private var rates: PayRates
    @State private var choosingType = false
    @State private var choosingDay = false
    @State private var confirmsDelete = false
    /// The parts of the pay are shown on the summary.
    @State private var showsDetails = false

    /// A new shift.
    init(type: ShiftType, day: Date, pay: WorkPay, types: [ShiftType], shifts: [WorkShift], onSave: @escaping (Date) -> Void) {
        let times = WorkTime.suggestedTimes(for: type, on: day, shifts: shifts)
        existing = nil
        minuteStep = WorkTime.rounds ? WorkTime.quarter : 1
        self.pay = pay
        self.types = types
        self.onSave = onSave
        _step = State(initialValue: .start)
        _settledStep = State(initialValue: .start)
        _type = State(initialValue: type)
        _day = State(initialValue: day)
        _start = State(initialValue: times.start)
        _end = State(initialValue: times.end)
        _hasClosing = State(initialValue: type.hasClosing)
        _rates = State(initialValue: pay.rates(for: type))
    }

    /// Open a saved shift.
    init(shift: WorkShift, pay: WorkPay, types: [ShiftType], onSave: @escaping (Date) -> Void) {
        let isRounded = WorkTime.isOnQuarter(shift.start) && WorkTime.isOnQuarter(shift.end)
        existing = shift
        minuteStep = WorkTime.rounds && isRounded ? WorkTime.quarter : 1
        self.pay = pay
        self.types = types
        self.onSave = onSave
        _step = State(initialValue: .summary)
        _settledStep = State(initialValue: .summary)
        _type = State(initialValue: shift.type(in: types))
        _day = State(initialValue: shift.start)
        _start = State(initialValue: shift.start)
        _end = State(initialValue: shift.end)
        _hasClosing = State(initialValue: shift.hasClosing)
        _rates = State(initialValue: shift.rates)
    }

    private var isEditing: Bool { existing != nil }
    /// What a saved shift would be paid by today, when that is something else.
    private var todaysRates: PayRates? {
        guard isEditing, let type else { return nil }
        let today = pay.rates(for: type)
        return today == rates ? nil : today
    }

    private var times: (start: Date, end: Date) { WorkTime.times(on: day, from: start, to: end) }
    private var result: ShiftPay { ShiftPay(from: times.start, to: times.end, hasClosing: hasClosing, rates: rates) }
    private var hasHours: Bool { result.minutes > 0 }
    private var endsNextDay: Bool { !Calendar.current.isDate(times.start, inSameDayAs: times.end) }

    /// The steps that can be opened now. The summary waits for an end that isn't the same as the start.
    private var openSteps: [Step] {
        // A page on its way out stays until it is off the screen.
        hasHours || settledStep == .summary ? Step.allCases : [.start, .end]
    }

    // MARK: Navigation

    private func go(to next: Step) {
        withAnimation(.easeInOut(duration: 0.3)) { step = next }
    }

    private func change(_ target: Step) {
        before = (start, end)
        go(to: target)
    }

    private func forward() {
        switch step {
        case .start: go(to: before != nil && hasHours ? .summary : .end)
        case .end: if hasHours { go(to: .summary) }
        case .summary: break
        }
    }

    private func back() {
        if let before {
            (start, end) = before
            go(to: .summary)
        } else if isEditing {
            dismiss()
        } else if let previous = Step(rawValue: step.rawValue - 1) {
            go(to: previous)
        }
    }

    private var bottomAction: StepAction {
        if step == .summary {
            return StepAction(title: L("Save"), font: AppFont.primaryButton, isEnabled: hasHours) {
                // Not on a second tap on NEXT, while the summary is still on its way in.
                if settledStep == .summary { save() }
            }
        }
        let canGoOn = step == .start || hasHours
        if before != nil { return StepAction(title: L("Done"), isEnabled: canGoOn, action: forward) }
        return StepAction(isEnabled: canGoOn, hasArrow: true, action: forward)
    }

    private func save() {
        let times = times
        if let existing {
            existing.start = times.start
            existing.end = times.end
            // One whose type is deleted keeps it, until you choose another.
            if let type { existing.typeID = type.id }
            existing.hasClosing = hasClosing
            existing.rates = rates
        } else {
            context.insert(WorkShift(start: times.start, end: times.end, typeID: type?.id, hasClosing: hasClosing, rates: rates))
        }
        context.saveOrWarn()
        onSave(times.start)
        dismiss()
    }

    private func choose(_ chosen: ShiftType) {
        if chosen.id != type?.id {
            type = chosen
            rates = pay.rates(for: chosen)
            hasClosing = chosen.hasClosing
        }
        choosingType = false
    }

    // MARK: Body

    var body: some View {
        let openSteps = openSteps
        VStack(spacing: 0) {
            StepTopBar(closes: true) { dismiss() }
                .overlay(alignment: .topTrailing) {
                    if isEditing && step == .summary {
                        shiftMenu
                            .padding(.trailing, Spacing.screen)
                    }
                }
            StepPager(pages: openSteps, current: $step, allowsSwiping: !isEditing, onSettle: { if $0 == step { settledStep = $0 } }, page: page)
            StepButtons(action: bottomAction, canGoBack: isEditing || step != .start || before != nil, onBack: back)
            if isEditing {
                Color.clear.frame(height: Spacing.l)
            } else {
                PageDots(count: Step.allCases.count, openCount: openSteps.count, selection: Binding(
                    get: { step.rawValue },
                    set: { if $0 < openSteps.count { go(to: openSteps[$0]) } }))
                    .padding(.bottom, Spacing.xxs)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onChange(of: step) { _, new in
            if new == .summary { before = nil }
        }
        .sheet(isPresented: $choosingType) { typeSheet }
        .sheet(isPresented: $choosingDay) { daySheet }
        .confirmationDialog(L("Delete this shift?"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(L("Delete shift"), role: .destructive) {
                dismiss()
                if let existing { context.delete(existing) }
                context.saveOrWarn()
            }
            Button(L("Cancel"), role: .cancel) {}
        }
    }

    /// ⋯ on a saved shift, as on a saved transaction.
    private var shiftMenu: some View {
        Menu {
            Button(L("Delete shift"), systemImage: "trash", role: .destructive) { confirmsDelete = true }
        } label: {
            ToolbarIcon(symbol: "ellipsis")
        }
        .accessibilityLabel(L("More"))
    }

    @ViewBuilder
    private func page(_ step: Step) -> some View {
        switch step {
        case .start:
            timePage(L("Start time"), time: $start, note: nil)
        case .end:
            timePage(L("End time"), time: $end, note: hoursNote)
        case .summary:
            summary
        }
    }

    // MARK: Times

    private func timePage(_ title: String, time: Binding<Date>, note: String?) -> some View {
        StepPage(title: title) {
            VStack(spacing: Spacing.m) {
                Spacer()
                Card {
                    TimeField(time: time, step: minuteStep, label: title)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, Spacing.screen)
                // Keeps its place when it is empty, so the wheels are equally high on both pages.
                Text(note ?? " ")
                    .font(AppFont.body)
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .accessibilityHidden(note == nil)
                Spacer()
            }
        }
    }

    /// How long the shift is, under the end time.
    private var hoursNote: String {
        let hours = WorkTime.text(minutes: result.minutes)
        if !hasHours { return L("Choose when the shift ended.") }
        return endsNextDay ? L("\(hours). Ends the next day.") : hours
    }

    // MARK: Summary

    private var summary: some View {
        StepPage {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: Spacing.l) {
                    Button { choosingType = true } label: {
                        ShiftTypeTile(type: type, hasClosing: hasClosing)
                            .frame(width: 120)
                    }
                    .buttonStyle(PressableStyle())
                    .allowsHitTesting(!types.isEmpty)
                    .accessibilityHint("Change shift type")

                    Button { choosingDay = true } label: {
                        DateBadge(date: day, title: day.heading(.dateTime.weekday(.wide)),
                                  subtitle: day.heading(.dateTime.month(.wide).year()))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(day.heading(.dateTime.weekday(.wide).day().month(.wide).year()))
                    .accessibilityHint("Change date")

                    summaryTimes
                    earnings
                    if let todaysRates { todaysPay(todaysRates) }
                }
                .foregroundStyle(Theme.ink)
                .padding(.vertical, Spacing.xs)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: showsDetails) { _, shown in
                // They can end below the edge of the screen (after they have opened, so the scroll view knows its new height).
                guard shown else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation { proxy.scrollTo(Self.detailsID, anchor: .bottom) }
                }
            }
            }
        }
    }

    /// Start → end, with the hours between them.
    private var summaryTimes: some View {
        VStack(spacing: Spacing.s) {
            HStack(spacing: Spacing.m) {
                timeButton(L("Start"), time: times.start, step: .start)
                    .accessibilityHint("Change start time")
                VStack(spacing: Spacing.xxs) {
                    Text(WorkTime.text(minutes: result.minutes))
                        .font(AppFont.caption)
                        .foregroundStyle(Theme.ink.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    SummaryArrow()
                }
                timeButton(L("End"), time: times.end, step: .end)
                    .accessibilityHint("Change end time")
            }
            if endsNextDay {
                Text("Ends the next day")
                    .font(AppFont.caption)
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
        }
        .padding(.horizontal, Spacing.screen)
    }

    private func timeButton(_ title: String, time: Date, step: Step) -> some View {
        let clock = time.text(.dateTime.hour().minute())
        return Button { change(step) } label: { TimeLeaf(title: title, time: clock) }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("\(title) \(clock)")
    }

    /// What the shift comes to. The parts it is made of are shown when you ask for them.
    private var earnings: some View {
        VStack(spacing: Spacing.s) {
            SummaryAmount(text: WorkTime.money(result.totalMinor))
                .accessibilityLabel(L("What you earn"))
                .accessibilityValue(WorkTime.money(result.totalMinor))
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { showsDetails.toggle() }
            } label: {
                SummaryPill(title: showsDetails ? L("Hide details") : L("See details"),
                            symbol: showsDetails ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(PressableStyle())
            if showsDetails {
                details
                    .padding(.top, Spacing.xs)
                    .id(Self.detailsID)
            }
        }
        .padding(.horizontal, Spacing.screen)
    }

    private static let detailsID = "details"

    /// The parts of the pay, like the parts of an income. The closing addition is switched on and off here.
    private var details: some View {
        let canClose = rates.closingMinor > 0
        let hasOvertime = result.overtimeMinutes > 0
        return VStack(spacing: Spacing.s) {
            HStack(alignment: .bottom, spacing: Spacing.m) {
                part("\(WorkTime.text(minutes: result.minutes)) × \(WorkTime.money(rates.hourlyMinor))", result.hourlyMinor)
                if hasOvertime {
                    part(L("\(WorkTime.text(minutes: result.overtimeMinutes)) overtime"), result.overtimeMinor)
                } else if canClose {
                    closingBox
                }
            }
            .frame(maxWidth: Size.pillWidth * 2 + Spacing.m)
            // With overtime there are three of them, so this one goes below.
            if canClose && hasOvertime {
                closingBox
                    .frame(maxWidth: Size.pillWidth)
            }
        }
    }

    private func part(_ label: String, _ minor: Int, symbol: String? = nil) -> some View {
        StatBox(label: label, value: WorkTime.money(minor), tint: Theme.givingBox, trailingSymbol: symbol, height: Size.pillHeight)
    }

    /// The pay has changed since the shift was saved.
    private func todaysPay(_ today: PayRates) -> some View {
        VStack(spacing: Spacing.s) {
            Text("Your pay has changed since this shift was saved. It keeps the pay it had, unless you use today's.")
                .font(AppFont.caption)
                .foregroundStyle(Theme.ink.opacity(0.6))
                .multilineTextAlignment(.center)
            Button { rates = today } label: { SummaryPill(title: L("Use today's pay"), symbol: "arrow.clockwise") }
                .buttonStyle(PressableStyle())
        }
        .padding(.horizontal, Spacing.screen)
    }

    /// Tap to say whether you closed.
    private var closingBox: some View {
        Button { hasClosing.toggle() } label: {
            part(L("Closing addition"), rates.closingMinor, symbol: hasClosing ? "checkmark.circle.fill" : "circle")
                .opacity(hasClosing ? 1 : 0.5)
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: hasClosing)
        .accessibilityAddTraits(hasClosing ? .isSelected : [])
    }

    // MARK: Sheets

    private var typeSheet: some View {
        StepSheet(title: L("Choose shift type")) { choosingType = false } content: {
            ScrollView {
                TileSection(title: nil, items: types) { item in
                    Button { choose(item) } label: {
                        ShiftTypeTile(type: item, hourlyMinor: pay.rates(for: item).hourlyMinor, isSelected: item.id == type?.id)
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(Spacing.screen)
            }
        }
    }

    private var daySheet: some View {
        StepSheet(title: L("Date")) { choosingDay = false } content: {
            DateCard(date: $day)
        }
        // Picking a day is the whole answer.
        .onChange(of: day) { choosingDay = false }
    }
}
