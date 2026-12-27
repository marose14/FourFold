import SwiftUI

/// Wheels to pick a time of day, in steps of 1 or 15 minutes. SwiftUI's own `DatePicker` can't have steps.
struct TimeField: UIViewRepresentable {
    @Binding var time: Date
    /// Minutes between the times to choose from.
    var step = 1
    let label: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .wheels
        picker.tintColor = UIColor(Theme.slate)
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        picker.setContentHuggingPriority(.required, for: .horizontal)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.parent = self
        picker.locale = LanguageSetting.shared.locale
        picker.minuteInterval = step
        picker.accessibilityLabel = label
        if picker.date != time { picker.date = time }
    }

    /// Its own size: a form would otherwise squeeze it to the height of a line of text.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIDatePicker, context: Context) -> CGSize? {
        uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }

    final class Coordinator: NSObject {
        var parent: TimeField
        init(_ parent: TimeField) { self.parent = parent }

        @objc func changed(_ picker: UIDatePicker) { parent.time = picker.date }
    }
}
