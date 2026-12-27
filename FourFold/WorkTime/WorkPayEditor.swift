import SwiftUI
import SwiftData

/// What you are paid, and whether times are rounded: filled in the first time the page is used, and changed here later.
struct WorkPayEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    private let existing: WorkPay?

    @State private var hourlyText: String
    @State private var closingText: String
    @State private var overtimeText: String
    @State private var hoursText: String
    /// Kept on the phone when you save, like the rest of the page.
    @State private var roundsTime = WorkTime.rounds

    init(existing: WorkPay?) {
        self.existing = existing
        func text(_ minor: Int?) -> String { minor.map { $0 == 0 ? "" : Money.editableString($0) } ?? "" }
        _hourlyText = State(initialValue: text(existing?.hourlyMinor))
        _closingText = State(initialValue: text(existing?.closingMinor))
        _overtimeText = State(initialValue: text(existing?.overtimeMinor))
        _hoursText = State(initialValue: existing?.overtimeMinor == nil ? "" : WorkTime.hoursText(existing?.overtimeAfterMinutes ?? 0))
    }

    /// What is filled in. nil while something is missing or isn't a number.
    private var rates: PayRates? {
        guard let hourly = Money.parse(hourlyText), hourly > 0 else { return nil }
        var rates = PayRates(hourlyMinor: hourly)
        if !closingText.isEmpty {
            guard let closing = Money.parse(closingText), closing >= 0 else { return nil }
            rates.closingMinor = closing
        }
        // Overtime needs both the pay and the hours.
        if !overtimeText.isEmpty || !hoursText.isEmpty {
            guard let overtime = Money.parse(overtimeText), overtime > 0,
                  let minutes = WorkTime.minutes(fromHours: hoursText), minutes > 0, minutes < 24 * 60 else { return nil }
            rates.overtimeMinor = overtime
            rates.overtimeAfterMinutes = minutes
        }
        return rates
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PayRow(title: L("Hourly pay"), text: $hourlyText)
                } footer: {
                    Text("Your usual pay. A shift type can have its own.")
                }

                Section {
                    PayRow(title: L("Closing addition"), text: $closingText)
                } footer: {
                    Text("Added once to a shift where you close. Leave it empty if you don't get one.")
                }

                Section {
                    PayRow(title: L("Overtime addition"), text: $overtimeText)
                    PayRow(title: L("Overtime after"), text: $hoursText, unit: L("hours"))
                } footer: {
                    overtimeFooter
                }

                Section {
                    Toggle("Round work time to 15 minutes", isOn: $roundsTime)
                        .tint(Theme.slate)
                } footer: {
                    Text("The start and end of a shift go in steps of 15 minutes. Off: to the minute. Shifts you have already added are not changed.")
                }

                if existing != nil {
                    Section {} footer: {
                        Text("Shifts you have already added keep the pay they were saved with.")
                    }
                }
            }
            .navigationTitle("My pay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(rates == nil)
                }
            }
        }
    }

    /// Shows with an example that the overtime addition comes on top of the hourly pay.
    @ViewBuilder
    private var overtimeFooter: some View {
        if let rates, let overtime = rates.overtimeMinor {
            let example = ShiftPay(minutes: rates.overtimeAfterMinutes + 120, hasClosing: false, rates: rates)
            Text("Added to the hourly pay for each hour of overtime. For example, a shift of \(WorkTime.text(minutes: example.minutes)) is \(WorkTime.text(minutes: example.minutes)) × \(WorkTime.money(rates.hourlyMinor)) + \(WorkTime.text(minutes: example.overtimeMinutes)) × \(WorkTime.money(overtime)) = \(WorkTime.money(example.totalMinor)).")
        } else {
            Text("Added to the hourly pay for the part of a shift that is longer than this. Leave both empty if you don't get overtime.")
        }
    }

    private func save() {
        guard let rates else { return }
        if let existing { existing.rates = rates } else { context.insert(WorkPay(rates: rates)) }
        UserDefaults.standard.set(roundsTime, forKey: WorkTime.roundsKey)
        context.saveOrWarn()
        dismiss()
    }
}
