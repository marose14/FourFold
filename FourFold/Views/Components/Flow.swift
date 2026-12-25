import SwiftUI

// Building blocks for step-by-step flows (add expense, add income, …).
// Like the tiles, they take plain values and get their look from the theme.

// MARK: - Step screen

/// The button at the bottom of a step screen, e.g. NEXT or SAVE.
struct StepAction {
    var title: String = L("Next")
    var tint: Color = Theme.beige
    var font: Font = AppFont.button
    var isEnabled: Bool = true
    var action: () -> Void
}

/// One screen of a step-by-step flow: a back arrow at the top, an optional title, the content,
/// then a button and a progress bar pinned to the bottom. The whole screen changes with each step;
/// for a flow where only the middle moves, see `StepPager`.
struct StepScreen<Content: View>: View {
    var title: String?
    /// 0…1, how far along the flow is. nil hides the bar.
    var progress: Double?
    /// The button at the bottom. nil hides it.
    var bottomAction: StepAction?
    var onBack: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            StepTopBar(onBack: onBack)
            StepPage(title: title, content: content)

            if let bottomAction {
                StepButton(action: bottomAction)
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

/// The back arrow at the top of a flow.
struct StepTopBar: View {
    var onBack: () -> Void

    var body: some View {
        HStack {
            ToolbarIconButton(symbol: "arrow.left", accessibilityLabel: L("Back"), action: onBack)
            Spacer()
        }
        .padding(.horizontal, Spacing.xs)
    }
}

/// The button under the steps of a flow.
struct StepButton: View {
    let action: StepAction

    var body: some View {
        BigButton(title: action.title, tint: action.tint, font: action.font,
                  isEnabled: action.isEnabled, action: action.action)
            .padding(.horizontal, Spacing.xl)
            .padding(.top, Spacing.m)
    }
}

/// The part of a flow that belongs to one step: an optional title and the content.
struct StepPage<Content: View>: View {
    var title: String?
    /// Extra room above the title, when something in the top bar hangs below it.
    var titleInset: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            if let title {
                Text(title.uppercased())
                    .font(AppFont.stepTitle)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.top, Spacing.s + titleInset)
                    .padding(.horizontal, Spacing.screen)
                    .accessibilityAddTraits(.isHeader)
            }

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Pager

/// The steps of a flow as pages to swipe between, like the pages on the home screen.
///
/// `pages` ends with the last page that may be opened: one that is not in it can't be swiped to.
struct StepPager<Step: Hashable, Page: View>: View {
    let pages: [Step]
    /// The page shown. Changes halfway through a swipe; set it (in an animation) to turn to another page.
    @Binding var current: Step
    /// Called when the pages have come to rest on a page.
    var onSettle: (Step) -> Void
    @ViewBuilder var page: (Step) -> Page

    var body: some View {
        ScrollViewReader { scroller in
            GeometryReader { outer in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(pages, id: \.self) { step in
                            page(step)
                                .containerRelativeFrame([.horizontal, .vertical])
                                .id(step)
                        }
                    }
                    .scrollTargetLayout()
                    .onGeometryChange(for: Int?.self) { proxy in
                        let place = -proxy.frame(in: .scrollView(axis: .horizontal)).minX / max(outer.size.width, 1)
                        return abs(place - place.rounded()) < 0.002 ? Int(place.rounded()) : nil
                    } action: { index in
                        if let index, pages.indices.contains(index) { onSettle(pages[index]) }
                    }
                }
                .scrollTargetBehavior(.paging)
                .scrollIndicators(.hidden)
                .scrollPosition(id: Binding(get: { current }, set: { if let new = $0 { current = new } }))
            }
            // iOS 17 opens on the first page whatever `scrollPosition` says, e.g. for a bill that starts on the summary.
            .onAppear { scroller.scrollTo(current, anchor: .leading) }
        }
    }
}

// MARK: - Progress bar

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
