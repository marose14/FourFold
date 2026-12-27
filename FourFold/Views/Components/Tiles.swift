import SwiftUI

// Reusable building blocks for grid screens (Accounts, and later others).
// They only take plain values (text, symbol, colour), never models, so they can
// be used anywhere. Their look comes from Theme / AppFont / Spacing / Radius / Size.

// MARK: - Icon tile

/// A rounded tile with an icon, a title and an optional subtitle,
/// e.g. an account in the Accounts grid.
struct IconTile: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = Theme.assetTile
    /// Colour of the icon and the text.
    var foreground: Color = Theme.ink
    var dimmed: Bool = false
    /// Shows a border, e.g. the chosen account.
    var isSelected: Bool = false

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Image(symbol: symbol)
                .font(AppFont.icon(Size.tileIcon))
                .frame(height: Size.tileIcon + 4)
            VStack(spacing: 2) {
                Text(title.uppercased())
                    .font(AppFont.tileTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let subtitle {
                    Text(subtitle)
                        .font(AppFont.tileSubtitle)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, Spacing.xs)
        .frame(maxWidth: .infinity, minHeight: Size.tileHeight)
        .background(tint, in: RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                    .strokeBorder(Theme.ink, lineWidth: Size.selectionBorder)
            }
        }
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A grid of tiles, three per row, with an optional section header above it
/// and optional extra tiles (e.g. an "Add new" tile) after the items.
/// It can also be one row that scrolls sideways, on a page with `Spacing.screen` at the sides.
struct TileSection<Item: Identifiable, Tile: View, Trailing: View>: View {
    var title: String?
    let items: [Item]
    var columns: Int = 3
    /// Keeps the tiles in one row to scroll sideways, when there are more than `columns`.
    var scrolls = false
    /// Puts the first item where the second one is, when you hold and drag a tile. nil: they can't be moved.
    var onMove: ((Item, Item) -> Void)? = nil
    @ViewBuilder var tile: (Item) -> Tile
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            if let title {
                SectionHeader(text: title)
            }
            if scrolls && items.count + (Trailing.self == EmptyView.self ? 0 : 1) > columns {
                row
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.tileGap), count: columns),
                          spacing: Spacing.tileGap) {
                    tiles
                }
            }
        }
    }

    @ViewBuilder
    private var tiles: some View {
        ForEach(items) { item in
            tile(item)
                .movable(item, in: items, onMove: onMove)
        }
        trailing()
    }

    /// Goes to the edges of the screen, with half a tile showing at the right so you see that there are more.
    private var row: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.tileGap) {
                Group { tiles }
                    .containerRelativeFrame(.horizontal) { width, _ in
                        max((width - Spacing.screen - CGFloat(columns) * Spacing.tileGap) / (CGFloat(columns) + 0.5), 0)
                    }
            }
            .padding(.horizontal, Spacing.screen)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Spacing.screen)
    }
}

extension TileSection where Trailing == EmptyView {
    init(title: String?, items: [Item], columns: Int = 3, onMove: ((Item, Item) -> Void)? = nil,
         @ViewBuilder tile: @escaping (Item) -> Tile) {
        self.init(title: title, items: items, columns: columns, onMove: onMove, tile: tile, trailing: { EmptyView() })
    }
}

// MARK: - Circle tile

/// A filled circle with a white icon and a name, e.g. a category.
/// The name uses a dark shade of the circle's colour so it is easy to read.
struct CircleTile: View {
    let symbol: String
    let title: String
    /// The circle's colour as hex, e.g. "9BAA92".
    var colorHex: String = "DBD3C9"
    var iconColor: Color = .white
    /// Small number in the corner, e.g. how many sub-categories there are.
    var badge: Int? = nil
    var dimmed: Bool = false
    /// Shows a border around the circle, e.g. the chosen category.
    var isSelected: Bool = false
    /// Room at the sides of the title. Less of it in small circles, so that long words fit on one line.
    var titleInset: CGFloat = Spacing.s

    var body: some View {
        let fill = Color(hex: colorHex)
        let textColor = Theme.readableText(on: colorHex)

        ZStack {
            Circle().fill(fill)
            if isSelected {
                Circle().strokeBorder(Theme.ink, lineWidth: Size.selectionBorder)
            }
            VStack(spacing: Spacing.xs) {
                Image(symbol: symbol)
                    .font(AppFont.icon(Size.circleIcon))
                    .foregroundStyle(iconColor)
                    .frame(height: Size.circleIcon + 4)
                Text(title.uppercased())
                    .font(AppFont.circleTitle)
                    .foregroundStyle(textColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, titleInset)
        }
        .frame(maxWidth: Size.circleTile)
        .aspectRatio(1, contentMode: .fit)
        .overlay(alignment: .topTrailing) {
            if let badge, badge > 0 {
                Text("\(badge)")
                    .font(AppFont.caption)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(textColor, in: Circle())
                    .accessibilityLabel("\(badge) sub-categories")
            }
        }
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Text

/// Uppercase section header, e.g. "DEBIT".
struct SectionHeader: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(AppFont.sectionTitle)
            .tracking(Tracking.caps)
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A small caption above a big value, e.g. "TOTAL" / "kr -184 098".
struct HeadlineValue: View {
    let label: String
    let value: String
    var valueColor: Color = Theme.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(AppFont.caption)
                .tracking(Tracking.caps)
                .foregroundStyle(Theme.ink.opacity(0.7))
            Text(value)
                .font(AppFont.largeValue)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Totals side by side under a calendar, e.g. "Left to pay" / "kr 4 200".
struct SmallTotal: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.6))
            Text(value)
                .font(AppFont.title)
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Empty page

/// What a page shows before there is anything on it: an icon, what the page is for, and a button to start.
struct EmptyState: View {
    let symbol: String
    let title: String
    let text: String
    let buttonTitle: String
    var action: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s) {
            Image(systemName: symbol)
                .font(AppFont.icon(34, weight: .regular))
                .foregroundStyle(Theme.slate)
            Text(title)
                .font(AppFont.title)
            Text(text)
                .font(AppFont.body)
                .foregroundStyle(Theme.ink.opacity(0.65))
                .multilineTextAlignment(.center)
            Button(action: action) {
                Text(buttonTitle.uppercased())
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Spacing.l)
                    .frame(height: 44)
                    .background(Theme.beige, in: Capsule())
            }
            .buttonStyle(PressableStyle())
            .padding(.top, Spacing.xs)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.m)
    }
}

// MARK: - Stat box

/// A label with a value in a rounded box below it, e.g. "Given this year" / "3 460".
struct StatBox: View {
    let label: String
    let value: String
    var tint: Color = Theme.beige
    /// Small icon after the value, e.g. a pencil when the box can be tapped to edit.
    var trailingSymbol: String? = nil
    var height: CGFloat = Size.statBoxHeight

    var body: some View {
        VStack(spacing: Spacing.xxs) {
            Text(label)
                .font(AppFont.label)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: Spacing.xs) {
                Text(value)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .font(AppFont.icon(17))
                }
            }
                .font(AppFont.value)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, Spacing.s)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(tint, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Toolbar buttons

/// A plain icon button with a full-size tap target, for the top of a screen.
struct ToolbarIconButton: View {
    let symbol: String
    let accessibilityLabel: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolbarIcon(symbol: symbol)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

/// The ☰ button that opens a drop-down menu. Pass the menu items as content:
///
///     HamburgerMenu {
///         Button("Add account", systemImage: "plus") { … }
///     }
struct HamburgerMenu<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            ToolbarIcon(symbol: "line.3.horizontal")
        }
        .accessibilityLabel("Menu")
    }
}

/// The icon of a toolbar button, for buttons that need their own action or menu.
struct ToolbarIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(AppFont.icon(Size.toolbarIcon, weight: .medium))
            .foregroundStyle(Theme.ink)
            .frame(width: Size.tapTarget, height: Size.tapTarget)
            .contentShape(Rectangle())
    }
}

private struct PreviewItem: Identifiable { let id: Int; let name: String; let owed: Bool }

#Preview("Components") {
    let items = [PreviewItem(id: 1, name: "Savings", owed: false),
                 PreviewItem(id: 2, name: "BSU", owed: false),
                 PreviewItem(id: 3, name: "Credit card", owed: true)]

    return VStack(alignment: .leading, spacing: Spacing.l) {
        HeadlineValue(label: "Total", value: "kr -184 098")
        TileSection(title: "Savings", items: items) { item in
            IconTile(symbol: "banknote.fill", title: item.name, subtitle: "kr 12 000",
                     tint: item.owed ? Theme.liabilityTile : Theme.assetTile)
        }
        TileSection(title: "Expense categories", items: items) { item in
            CircleTile(symbol: "cart.fill", title: item.name, colorHex: item.owed ? "CDB4B8" : "9BAA92", badge: item.owed ? 2 : nil)
        } trailing: {
            CircleTile(symbol: "plus", title: "Add new")
        }
        HStack(spacing: Spacing.m) {
            StatBox(label: "Given this year", value: "3 460")
            StatBox(label: "Left to give", value: "14 984")
        }
    }
    .padding(Spacing.screen)
    .background(Theme.background)
}
