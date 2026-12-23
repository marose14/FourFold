import SwiftUI
import UIKit

// Typing an amount: instead of the number keyboard, a calculator pops up, so you can
// type "120 + 45,50" or "899 ÷ 3" straight into the field. The sum is worked out as you
// type (shown above the keys); = puts the result in the field, DONE does that and closes it.
// Anything that reads an amount (`Money.parse`) understands a sum too, so a field left
// holding "25 + 12" still counts as 37.

// MARK: - The maths

enum Calculator {
    /// The operators as shown in the field.
    static let plus = "+", minus = "−", times = "×", divide = "÷"

    private static let operatorCharacters: Set<Character> = ["+", "-", "−", "×", "*", "x", "÷", "/"]

    /// True when the text is a sum to work out rather than a plain number ("-250" is plain).
    static func isExpression(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.dropFirst().contains { operatorCharacters.contains($0) }
    }

    /// "120 + 45,50 × 2" → 211. Multiplying and dividing go before adding and subtracting.
    /// Spaces are ignored ("1 234,50"), "," and "." both mark decimals, and an operator left
    /// at the end is ignored (so the sum shows while typing). nil when it isn't a sum of numbers
    /// or divides by zero.
    static func evaluate(_ text: String) -> Decimal? {
        var normalized = ""
        for ch in text {
            switch ch {
            case " ", "\u{00A0}", "\u{202F}": continue
            case ",": normalized.append(".")
            case "−", "-": normalized.append("-")
            case "×", "*", "x", "X": normalized.append("*")
            case "÷", "/": normalized.append("/")
            default: normalized.append(ch)
            }
        }
        normalized = normalized.replacingOccurrences(of: "kr", with: "")
        var chars = Array(normalized)
        while let last = chars.last, "+-*/".contains(last), chars.count > 1 { chars.removeLast() }
        guard !chars.isEmpty else { return nil }

        var i = 0
        func number() -> Decimal? {
            var negative = false
            while i < chars.count, chars[i] == "-" || chars[i] == "+" {
                if chars[i] == "-" { negative.toggle() }
                i += 1
            }
            let start = i
            var dots = 0
            while i < chars.count, chars[i].isNumber || chars[i] == "." {
                if chars[i] == "." { dots += 1 }
                i += 1
            }
            let digits = String(chars[start..<i])
            guard dots <= 1, digits.contains(where: \.isNumber),
                  let value = Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
            return negative ? -value : value
        }

        guard var term = number() else { return nil }
        var total = Decimal(0)
        while i < chars.count {
            let op = chars[i]
            i += 1
            guard let next = number() else { return nil }
            switch op {
            case "*": term *= next
            case "/":
                guard next != 0 else { return nil }
                term /= next
            case "+": total += term; term = next
            case "-": total += term; term = -next
            default: return nil
            }
        }
        return total + term
    }
}

// MARK: - Spaces in big numbers

/// Amount fields show "1 000 + 2 500,50" while their text stays "1000 + 2500,50".
enum AmountGrouping {
    private static let space: Character = "\u{00A0}"   // the same as in `Money.format`; never breaks a line

    static func grouped(_ text: String) -> String {
        var result = "", digits = ""
        var isDecimals = false
        func flush() {
            for (i, digit) in digits.enumerated() {
                if !isDecimals, i > 0, (digits.count - i).isMultiple(of: 3) { result.append(space) }
                result.append(digit)
            }
            digits = ""
        }
        for ch in text {
            if ch.isNumber {
                digits.append(ch)
            } else {
                flush()
                isDecimals = ch == "," || ch == "."
                result.append(ch)
            }
        }
        flush()
        return result
    }

    /// Takes away spaces inside numbers, also in pasted text. The ones around + − × ÷ stay.
    static func ungrouped(_ text: String) -> String {
        text.replacingOccurrences(of: "(?<=[0-9])[ \\u00A0\\u202F]+(?=[0-9])", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[\\u00A0\\u202F]", with: "", options: .regularExpression)
    }
}

// MARK: - Keys

enum CalculatorKey: Hashable {
    case digit(String)
    case comma
    case op(String)
    case backspace
    case clear
    case equals
    case done
}

/// What a key does to the text in the field. Everything is typed at the end, like a calculator.
enum CalculatorEditing {
    static func apply(_ key: CalculatorKey, to text: String) -> String {
        var t = text
        switch key {
        case .digit(let d):
            if currentNumber(t) == "0" { t.removeLast() }   // "0" then "5" is "5", not "05"
            t += d
        case .comma:
            let number = currentNumber(t)
            if number.contains(",") || number.contains(".") { return t }
            t += (number.isEmpty || number == "-") ? "0," : ","
        case .op(let o):
            if t.isEmpty {
                return o == Calculator.minus ? "-" : t   // a minus first makes a negative number
            }
            if t == "-" { return t }
            if endsWithOperator(t) { t.removeLast(3) }   // change the operator
            if t.hasSuffix(",") { t.removeLast() }
            t += " \(o) "
        case .backspace:
            if endsWithOperator(t) { t.removeLast(3) } else if !t.isEmpty { t.removeLast() }
        case .clear:
            t = ""
        case .equals, .done:
            if Calculator.isExpression(t), let value = Money.parse(t) {
                t = Money.editableString(value)
            }
        }
        return t
    }

    /// The number being typed: everything after the last operator.
    private static func currentNumber(_ text: String) -> String {
        if let space = text.lastIndex(of: " ") { return String(text[text.index(after: space)...]) }
        return text
    }

    private static func endsWithOperator(_ text: String) -> Bool {
        text.count >= 3 && text.hasSuffix(" ")
    }
}

// MARK: - Keypad

/// What the keypad shows: the text in the field, to work out the sum above the keys.
final class CalculatorModel: ObservableObject {
    @Published var text = ""
    var currencySymbol = "kr"
}

/// The calculator, in the app's colours: white number keys, beige operators, a pink C,
/// and a dark DONE button.
struct CalculatorKeypad: View {
    @ObservedObject var model: CalculatorModel
    let onKey: (CalculatorKey) -> Void

    static let keyHeight: CGFloat = 50
    static let gap: CGFloat = 8
    static let resultHeight: CGFloat = 30
    /// Everything above the home indicator.
    static var height: CGFloat { resultHeight + keyHeight * 5 + gap * 5 + Spacing.s }

    var body: some View {
        VStack(spacing: Self.gap) {
            result
            row([.clear, .op(Calculator.divide), .op(Calculator.times), .backspace])
            row([.digit("7"), .digit("8"), .digit("9"), .op(Calculator.minus)])
            row([.digit("4"), .digit("5"), .digit("6"), .op(Calculator.plus)])
            row([.digit("1"), .digit("2"), .digit("3"), .equals])
            // DONE is two keys wide.
            HStack(spacing: Self.gap) {
                HStack(spacing: Self.gap) {
                    key(.comma)
                    key(.digit("0"))
                }
                .frame(maxWidth: .infinity)
                key(.done)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Spacing.xs + 2)
        .padding(.top, Spacing.xxs)
        .padding(.bottom, Spacing.xs)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(hex: "F4EEF0"))
    }

    /// "= 165,50 kr" while a sum is being typed.
    private var result: some View {
        HStack {
            Spacer()
            if Calculator.isExpression(model.text) {
                if let value = Money.parse(model.text) {
                    Text("= \(AmountGrouping.grouped(Money.editableString(value))) \(model.currencySymbol)")
                        .foregroundStyle(Theme.slate)
                } else {
                    Text("Not a number")
                        .foregroundStyle(Theme.warningText)
                }
            }
        }
        .font(AppFont.title)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, Spacing.xs)
        .frame(height: Self.resultHeight)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func row(_ keys: [CalculatorKey]) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(keys, id: \.self) { key($0) }
        }
    }

    private func key(_ key: CalculatorKey) -> some View {
        let style = Self.style(for: key)
        let shape = RoundedRectangle(cornerRadius: Radius.box - 6, style: .continuous)
        return Button {
            onKey(key)
        } label: {
            Group {
                if let symbol = style.symbol {
                    Image(systemName: symbol)
                        .font(AppFont.icon(20, weight: .medium))
                } else {
                    Text(style.title)
                        .font(key == .done ? AppFont.button : AppFont.title)
                        .tracking(key == .done ? Tracking.caps : 0)
                }
            }
            .foregroundStyle(style.foreground)
            .frame(maxWidth: .infinity, minHeight: Self.keyHeight, maxHeight: Self.keyHeight)
            .background(style.background, in: shape)
            .shadow(color: Theme.ink.opacity(style.background == .white ? 0.07 : 0), radius: 1, y: 1)
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(style.accessibilityLabel)
    }

    private struct KeyStyle {
        var title = ""
        var symbol: String?
        var background: Color = .white
        var foreground: Color = Theme.ink
        var accessibilityLabel: String
    }

    private static func style(for key: CalculatorKey) -> KeyStyle {
        switch key {
        case .digit(let d):
            return KeyStyle(title: d, accessibilityLabel: d)
        case .comma:
            return KeyStyle(title: ",", accessibilityLabel: L("Decimal comma"))
        case .op(let o):
            let (symbol, label): (String, String) = {
                switch o {
                case Calculator.plus: return ("plus", L("Plus"))
                case Calculator.minus: return ("minus", L("Minus"))
                case Calculator.times: return ("multiply", L("Times"))
                default: return ("divide", L("Divided by"))
                }
            }()
            return KeyStyle(symbol: symbol, background: Theme.beige, accessibilityLabel: label)
        case .backspace:
            return KeyStyle(symbol: "delete.left", background: Theme.beige, accessibilityLabel: L("Delete"))
        case .clear:
            return KeyStyle(title: "C", background: Theme.pink, accessibilityLabel: L("Clear"))
        case .equals:
            return KeyStyle(symbol: "equal", background: Theme.slateLight, foreground: .white,
                            accessibilityLabel: L("Equals"))
        case .done:
            return KeyStyle(title: L("DONE"), background: Theme.slate, foreground: .white, accessibilityLabel: L("Done"))
        }
    }
}

// MARK: - The field

/// A text field for an amount that opens the calculator instead of the keyboard.
/// - Parameters:
///   - isFocused: optional; true while the calculator is open, and set to true to open it.
struct CalculatorField: UIViewRepresentable {
    var placeholder: String = "0"
    @Binding var text: String
    var font: UIFont = AppFont.uiFont(size: 17)
    var alignment: NSTextAlignment = .natural
    var currencySymbol: String = "kr"
    var isFocused: Binding<Bool>? = nil
    /// Shrinks the text to fit a long sum (for the big amount fields).
    var shrinksToFit = false

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = CalculatorTextField()
        field.delegate = context.coordinator
        field.placeholder = AmountGrouping.grouped(placeholder)
        field.text = AmountGrouping.grouped(text)
        field.font = font
        field.textAlignment = alignment
        field.textColor = UIColor(Theme.ink)
        field.tintColor = UIColor(Theme.slate)
        field.adjustsFontSizeToFitWidth = shrinksToFit
        field.minimumFontSize = font.pointSize * 0.4
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        field.inputView = context.coordinator.makeKeypad()
        context.coordinator.field = field
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        let shown = AmountGrouping.grouped(text)
        if field.text != shown { field.text = shown }
        context.coordinator.model.text = text
        context.coordinator.model.currencySymbol = currencySymbol
        field.placeholder = AmountGrouping.grouped(placeholder)
        if field.font != font { field.font = font }
        field.textAlignment = alignment
        if let isFocused {
            if isFocused.wrappedValue, !field.isFirstResponder {
                DispatchQueue.main.async { field.becomeFirstResponder() }
            } else if !isFocused.wrappedValue, field.isFirstResponder {
                DispatchQueue.main.async { field.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        let natural = uiView.intrinsicContentSize
        return CGSize(width: proposal.width ?? max(natural.width, 60), height: natural.height)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: CalculatorField
        weak var field: UITextField?
        let model = CalculatorModel()

        init(_ parent: CalculatorField) { self.parent = parent }

        func makeKeypad() -> UIView {
            let keypad = CalculatorKeypad(model: model) { [weak self] key in self?.press(key) }
            let host = UIHostingController(rootView: keypad)
            host.view.backgroundColor = .clear
            host.view.translatesAutoresizingMaskIntoConstraints = false

            let container = KeypadInputView(frame: .zero, inputViewStyle: .default)
            container.allowsSelfSizing = true
            container.translatesAutoresizingMaskIntoConstraints = false
            container.backgroundColor = UIColor(Color(hex: "F4EEF0"))
            container.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                host.view.topAnchor.constraint(equalTo: container.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: container.safeAreaLayoutGuide.bottomAnchor),
                host.view.heightAnchor.constraint(equalToConstant: CalculatorKeypad.height),
            ])
            container.host = host
            return container
        }

        func press(_ key: CalculatorKey) {
            UIDevice.current.playInputClick()
            let new = CalculatorEditing.apply(key, to: field?.text.map(AmountGrouping.ungrouped) ?? parent.text)
            setText(new)
            if key == .done {
                // Closed in the screen's state first, or the next update would open it again.
                parent.isFocused?.wrappedValue = false
                field?.resignFirstResponder()
            }
        }

        private func setText(_ new: String) {
            field?.text = AmountGrouping.grouped(new)
            model.text = new
            if parent.text != new { parent.text = new }
        }

        /// Pasted, or typed on a real keyboard.
        @objc func editingChanged(_ field: UITextField) {
            let new = AmountGrouping.ungrouped(field.text ?? "")
            let shown = AmountGrouping.grouped(new)
            if field.text != shown {
                // The cursor stays the same distance from the end when the spaces move.
                let fromEnd = field.selectedTextRange.map { field.offset(from: field.endOfDocument, to: $0.end) } ?? 0
                field.text = shown
                let place = field.position(from: field.endOfDocument, offset: fromEnd) ?? field.endOfDocument
                field.selectedTextRange = field.textRange(from: place, to: place)
            }
            model.text = new
            if parent.text != new { parent.text = new }
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            if let isFocused = parent.isFocused, !isFocused.wrappedValue {
                DispatchQueue.main.async { isFocused.wrappedValue = true }
            }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            if let isFocused = parent.isFocused, isFocused.wrappedValue {
                DispatchQueue.main.async { isFocused.wrappedValue = false }
            }
        }
    }
}

/// The keypad's frame. Plays the keyboard click (when the user has it on).
private final class KeypadInputView: UIInputView, UIInputViewAudioFeedback {
    var host: UIViewController?
    var enableInputClicksWhenVisible: Bool { true }
}

/// Keeps the cursor at the end: the keys always type there.
private final class CalculatorTextField: UITextField {
    override func closestPosition(to point: CGPoint) -> UITextPosition? { endOfDocument }
}

// MARK: - Big amount field

/// A big amount input on a line, with the currency after it ("____ kr"). Opens the calculator.
struct AmountField: View {
    @Binding var text: String
    var currencySymbol: String = "kr"
    var focused: Binding<Bool>

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Spacing.xs) {
            VStack(spacing: Spacing.xxs) {
                CalculatorField(text: $text, font: AppFont.uiFont(size: 44), alignment: .center,
                                currencySymbol: currencySymbol, isFocused: focused, shrinksToFit: true)
                Rectangle()
                    .fill(Theme.ink.opacity(0.6))
                    .frame(height: 1)
            }
            Text(currencySymbol)
                .font(AppFont.title)
                .foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: 260)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Amount in \(currencySymbol)")
    }
}

extension AppFont {
    /// The UIKit version of an app font, with even-width digits (for the calculator fields).
    static func uiFont(size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        if let customFamily {
            let suffix: String = {
                switch weight {
                case .bold: return "Bold"
                case .semibold: return "SemiBold"
                case .medium: return "Medium"
                default: return "Regular"
                }
            }()
            if let font = UIFont(name: "\(customFamily)-\(suffix)", size: size) { return font }
        }
        return .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }
}
