import SwiftUI

/// The open ring from the Figma design: a progress segment over a remainder segment,
/// with rounded ends and a gap at the bottom.
struct ArcGauge<Center: View>: View {
    var fraction: Double
    var progressColor: Color
    var remainderColor: Color
    var lineWidth: CGFloat = Size.gaugeLine
    @ViewBuilder var center: () -> Center

    /// How much of the full circle the ring covers.
    private var sweep: Double { 0.75 }

    var body: some View {
        let f = min(max(fraction.isFinite ? fraction : 0, 0), 1)
        // Rotate so the gap is centred at the bottom.
        let startAngle = Angle.degrees(90 + (1 - sweep) * 180)
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round)

        ZStack {
            Circle()
                .trim(from: 0, to: sweep)
                .stroke(remainderColor, style: style)
                .rotationEffect(startAngle)
            if f > 0 {
                Circle()
                    .trim(from: 0, to: sweep * f)
                    .stroke(progressColor, style: style)
                    .rotationEffect(startAngle)
                // A small white dot marks where the progress ends.
                GeometryReader { geo in
                    let r = min(geo.size.width, geo.size.height) / 2
                    let angle = (startAngle.degrees + 360 * sweep * f) * .pi / 180
                    Circle()
                        .fill(.white)
                        .frame(width: lineWidth * 0.45, height: lineWidth * 0.45)
                        .position(x: geo.size.width / 2 + r * cos(angle),
                                  y: geo.size.height / 2 + r * sin(angle))
                }
                .allowsHitTesting(false)
            }
            // A clear gap between the ring and what sits inside it (the "+" button).
            center()
                .padding(lineWidth + 18)
        }
        .padding(lineWidth / 2)
        .animation(.easeOut(duration: 0.6), value: f)
    }
}

/// The "+" in the middle of a gauge: a solid slate button sitting in a soft beige halo.
/// It scales with the space it is given.
struct AddCircleButton: View {
    var accessibilityText: String = "Add transaction"
    var action: () -> Void

    @State private var taps = 0

    var body: some View {
        GeometryReader { geo in
            let space = min(geo.size.width, geo.size.height)
            let button = min(max(space * 0.46, 64), 104)
            ZStack {
                // Two faint rings around the button, like ripples.
                Circle()
                    .fill(Theme.beige.opacity(0.35))
                    .frame(width: button * 1.7, height: button * 1.7)
                Circle()
                    .fill(Theme.beige.opacity(0.7))
                    .frame(width: button * 1.32, height: button * 1.32)
                Button {
                    taps += 1
                    action()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Theme.slate.gradient)
                            .shadow(color: Theme.slate.opacity(0.35), radius: 12, x: 0, y: 6)
                        Image(systemName: "plus")
                            .font(AppFont.icon(button * 0.36, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .frame(width: button, height: button)
                    .contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.impact(weight: .light), trigger: taps)
                .accessibilityLabel(accessibilityText)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// The page indicator dots under the home pager.
struct PageDots: View {
    let count: Int
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                let isSelected = index == selection
                Button {
                    withAnimation { selection = index }
                } label: {
                    // Small dots; the selected page is a short bar. The tap area is bigger than the dot.
                    Capsule()
                        .fill(isSelected ? Theme.slate : Theme.slate.opacity(0.22))
                        .frame(width: isSelected ? 18 : 7, height: 7)
                        .frame(width: 22, height: Size.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Page \(index + 1) of \(count)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(.snappy(duration: 0.25), value: selection)
    }
}

/// Page title in the style of the prototype ("LAST 12 MONTHS"), one line high.
struct PageTitle: View {
    let text: String
    var subtitle: String? = nil

    var body: some View {
        VStack(spacing: 2) {
            Text(text.uppercased())
                .font(AppFont.pageTitle)
                .tracking(Tracking.caps)
            if let subtitle {
                Text(subtitle)
                    .font(AppFont.pageTitle)
            }
        }
        .foregroundStyle(Theme.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

// MARK: - Bottom tab bar

enum AppTab: Int, CaseIterable, Identifiable {
    case home, accounts, budgets, transactions

    var id: Int { rawValue }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .accounts: return "building.columns.fill"
        case .budgets: return "chart.pie.fill"
        case .transactions: return "list.bullet.rectangle.portrait.fill"
        }
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .accounts: return "Accounts"
        case .budgets: return "Budgets & categories"
        case .transactions: return "Transactions"
        }
    }
}

struct CustomTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 6) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(selection == tab ? Theme.slate : Theme.slateLight)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
    }
}

// MARK: - Small helpers

/// A coloured circle with an SF Symbol, used in lists.
struct SymbolBadge: View {
    let symbol: String
    let colorHex: String
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: colorHex))
            Image(systemName: symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

/// A row of colour swatches to pick from.
struct ColorSwatchPicker: View {
    @Binding var selection: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Theme.palette, id: \.self) { hex in
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 30, height: 30)
                        .overlay {
                            if hex == selection {
                                Circle().stroke(Theme.ink, lineWidth: 2).padding(-4)
                            }
                        }
                        .onTapGesture { selection = hex }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
        }
    }
}
