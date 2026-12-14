import SwiftUI

// Building blocks for step-by-step flows (add expense, add income, …).
// Like the tiles, they take plain values and get their look from the theme.

// MARK: - Step screen

/// The button at the bottom of a step screen, e.g. NEXT or SAVE.
struct StepAction {
    var title: String = "Next"
    var tint: Color = Theme.beige
    var font: Font = AppFont.button
    var isEnabled: Bool = true
    var action: () -> Void
}

/// One screen of a step-by-step flow: a back arrow at the top (with an optional
/// accessory to its right, e.g. the GIVE AWAY box), an optional title, the content,
/// then a button and a progress bar pinned to the bottom.
struct StepScreen<Content: View, Accessory: View>: View {
    var title: String?
    /// 0…1, how far along the flow is. nil hides the bar.
    var progress: Double?
    /// The button at the bottom. nil hides it.
    var bottomAction: StepAction?
    var onBack: () -> Void
    var content: () -> Content
    var accessory: () -> Accessory

    init(title: String?, progress: Double?, bottomAction: StepAction? = nil, onBack: @escaping () -> Void,
         @ViewBuilder content: @escaping () -> Content, @ViewBuilder accessory: @escaping () -> Accessory) {
        self.title = title
        self.progress = progress
        self.bottomAction = bottomAction
        self.onBack = onBack
        self.content = content
        self.accessory = accessory
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                ToolbarIconButton(symbol: "arrow.left", accessibilityLabel: "Back", action: onBack)
                Spacer()
                accessory()
                    .padding(.trailing, Spacing.screen - Spacing.xs)
            }
            .padding(.horizontal, Spacing.xs)

            if let title {
                Text(title.uppercased())
                    .font(AppFont.stepTitle)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.top, Spacing.s)
                    .padding(.horizontal, Spacing.screen)
                    .accessibilityAddTraits(.isHeader)
            }

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let bottomAction {
                BigButton(title: bottomAction.title, tint: bottomAction.tint, font: bottomAction.font,
                          isEnabled: bottomAction.isEnabled, action: bottomAction.action)
                    .padding(.horizontal, Spacing.xl)
                    .padding(.top, Spacing.m)
                    .padding(.bottom, progress == nil ? Spacing.l : 0)
            }

            if let progress {
                StepProgressBar(progress: progress)
                    .padding(.vertical, Spacing.l)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

extension StepScreen where Accessory == EmptyView {
    init(title: String?, progress: Double?, bottomAction: StepAction? = nil, onBack: @escaping () -> Void,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, progress: progress, bottomAction: bottomAction, onBack: onBack,
                  content: content, accessory: { EmptyView() })
    }
}

/// The thin bar at the bottom of a flow showing how far along you are.
struct StepProgressBar: View {
    let progress: Double

    var body: some View {
        let p = min(max(progress, 0), 1)
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.ink.opacity(0.15))
            Capsule().fill(Theme.ink)
                .frame(width: Size.progressWidth * p)
        }
        .frame(width: Size.progressWidth, height: Size.progressHeight)
        .animation(.easeOut(duration: 0.3), value: p)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int(p * 100)) percent")
    }
}

// MARK: - Buttons

/// A large rounded button with centred text, e.g. EXPENSE / INCOME or SAVE.
struct BigButton: View {
    let title: String
    var tint: Color = Theme.beige
    var height: CGFloat = Size.primaryButtonHeight
    var font: Font = AppFont.button
    var isEnabled: Bool = true
    /// Shows a border, e.g. the chosen option.
    var isSelected: Bool = false
    var action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.box, style: .continuous)
        Button(action: action) {
            Text(title.uppercased())
                .font(font)
                .tracking(Tracking.caps)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: Size.buttonMaxWidth, minHeight: height)
                .background(tint, in: shape)
                .overlay {
                    if isSelected {
                        shape.strokeBorder(Theme.ink, lineWidth: Size.selectionBorder)
                    }
                }
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressableStyle())
        .disabled(!isEnabled)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Inputs

/// A big amount input on a line, with the currency after it ("____ kr").
struct AmountField: View {
    @Binding var text: String
    var currencySymbol: String = "kr"
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Spacing.xs) {
            VStack(spacing: Spacing.xxs) {
                TextField("0", text: $text)
                    .font(AppFont.display)
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .keyboardType(.decimalPad)
                    .focused(focused)
                    .foregroundStyle(Theme.ink)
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

/// A white rounded card, e.g. around the calendar.
struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(Spacing.s)
            .background(.white, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
            .shadow(color: Theme.ink.opacity(0.08), radius: 12, y: 4)
    }
}
