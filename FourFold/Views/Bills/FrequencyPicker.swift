import SwiftUI

/// How often a bill comes: the usual choices in a menu, and "Custom" for any other number of
/// days, weeks, months or years.
struct FrequencyPicker: View {
    @Binding var frequency: BillFrequency
    /// The starting date, which decides the day it falls on.
    let start: Date
    /// Opens `CustomFrequencySheet`. Left to the screen: a sheet on one page of a `StepPager` doesn't always open.
    let onCustom: () -> Void

    var body: some View {
        Menu {
            ForEach(BillFrequency.presets, id: \.self) { preset in
                choice(preset.title, isChosen: preset == frequency) { frequency = preset }
            }
            Divider()
            choice(L("Custom…"), isChosen: !BillFrequency.presets.contains(frequency)) { onCustom() }
        } label: {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "repeat")
                    .font(AppFont.icon(15, weight: .medium))
                Text(frequency.title(from: start))
                    .font(AppFont.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "chevron.down")
                    .font(AppFont.icon(12))
                    .opacity(0.6)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Spacing.m)
            .frame(height: 44)
            .background(Theme.beige, in: Capsule())
        }
        .accessibilityLabel(L("How often"))
        .accessibilityValue(frequency.title(from: start))
    }

    @ViewBuilder
    private func choice(_ title: String, isChosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if isChosen { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}

/// Two wheels, e.g. 5 and weeks, with what it comes to written underneath.
struct CustomFrequencySheet: View {
    @State var frequency: BillFrequency
    let start: Date
    let onSave: (BillFrequency) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Spacing.m) {
            HStack {
                Button(L("Cancel")) { dismiss() }
                Spacer()
                Button(L("Done")) {
                    onSave(frequency)
                    dismiss()
                }
                .font(.body.weight(.semibold))
            }
            .foregroundStyle(Theme.slate)
            Text(L("How often"))
                .font(AppFont.title)
            HStack(spacing: 0) {
                Picker(L("Number"), selection: $frequency.count) {
                    ForEach(BillFrequency.counts, id: \.self) { Text("\($0)").tag($0) }
                }
                Picker(L("Unit"), selection: $frequency.unit) {
                    ForEach(BillFrequency.Unit.allCases) { Text($0.title(count: frequency.count)).tag($0) }
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 170)
            Text(frequency.title(from: start))
                .font(AppFont.body)
                .foregroundStyle(Theme.ink.opacity(0.7))
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.ink)
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.height(370)])
        .presentationDragIndicator(.visible)
    }
}
