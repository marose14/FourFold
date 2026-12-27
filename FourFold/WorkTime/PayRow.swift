import SwiftUI

/// An `AmountRow` in a form, which keeps track itself of whether its calculator is open.
struct PayRow: View {
    let title: String
    @Binding var text: String
    var placeholder = "0"
    /// Instead of "kr", e.g. "hours".
    var unit: String? = nil

    @State private var isFocused = false

    var body: some View {
        AmountRow(title: title, text: $text, currency: "NOK", isFocused: $isFocused, placeholder: placeholder, unit: unit)
    }
}
