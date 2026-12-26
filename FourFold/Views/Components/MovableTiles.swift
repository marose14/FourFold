import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// Moving tiles like apps on the home screen: hold one, then drag it. The others make room as it passes.

/// The tile being dragged now. One for the whole app, as only one can be dragged at a time.
@MainActor
private enum DraggedTile {
    static var id: AnyHashable?
}

extension View {
    /// Lets you hold and drag the tile to another place in `items`.
    /// - Parameter onMove: puts the first item where the second one is. nil: the tile can't be moved.
    @ViewBuilder
    func movable<Item: Identifiable>(_ item: Item, in items: [Item], onMove: ((Item, Item) -> Void)?) -> some View {
        if let onMove {
            self
                .onDrag {
                    DraggedTile.id = AnyHashable(item.id)
                    // Something has to be carried; other apps can't receive it.
                    let provider = NSItemProvider()
                    provider.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier,
                                                        visibility: .ownProcess) { done in
                        done(Data(), nil)
                        return nil
                    }
                    return provider
                }
                .onDrop(of: [.plainText], delegate: TileDrop(target: item, items: items, onMove: onMove))
        } else {
            self
        }
    }

    /// The outline a tile has while it is held or dragged.
    func tileOutline(_ shape: some Shape) -> some View {
        contentShape([.contextMenuPreview, .dragPreview], shape)
    }
}

/// Moves the dragged tile as soon as it is over another one, so you see where it lands.
private struct TileDrop<Item: Identifiable>: DropDelegate {
    let target: Item
    let items: [Item]
    let onMove: (Item, Item) -> Void

    /// nil when what is dragged comes from another section, or isn't a tile.
    private var dragged: Item? {
        items.first { AnyHashable($0.id) == DraggedTile.id }
    }

    func validateDrop(info: DropInfo) -> Bool { dragged != nil }

    func dropEntered(info: DropInfo) {
        guard let dragged, dragged.id != target.id else { return }
        withAnimation(.snappy) { onMove(dragged, target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        DraggedTile.id = nil
        return true
    }
}

// MARK: - The order that is saved

/// Something with a place in the user's own order.
protocol Orderable: PersistentModel {
    var sortOrder: Int { get set }
}

extension Account: Orderable {}
extension MoneyCategory: Orderable {}

extension ModelContext {
    /// Puts `item` where `target` is and saves. `all` is every one of them in the user's own order, hidden ones
    /// included, so those keep their place.
    @MainActor
    func move<Item: Orderable>(_ item: Item, to target: Item, in all: [Item]) {
        guard let from = all.firstIndex(where: { $0.persistentModelID == item.persistentModelID }),
              let to = all.firstIndex(where: { $0.persistentModelID == target.persistentModelID }), from != to else { return }
        var all = all
        all.insert(all.remove(at: from), at: to)
        for (index, item) in all.enumerated() where item.sortOrder != index { item.sortOrder = index }
        saveOrWarn()
    }
}

// MARK: - Pages with tiles

/// Rows in a white box with a heading, looking like a section of a `List`. For pages with tiles: a `List` takes
/// the hold for itself and lifts the whole row, so the tiles can't have their own menus there.
struct RowBox<Header: View, Content: View>: View {
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content

    /// The corners lists have on this version of iOS.
    private var radius: CGFloat {
        if #available(iOS 26, *) { return 26 }
        return 10
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            RowBoxHeader { header }
            VStack(spacing: 0) { content }
                .background(.white)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }
}

extension RowBox where Header == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(header: { EmptyView() }, content: content)
    }
}

/// A heading like the ones in a `List`.
struct RowBoxHeader<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(.footnote)
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// A row in a `RowBox`.
    /// - Parameter divider: a line under it; for every row but the last.
    func boxRow(divider: Bool = false) -> some View {
        frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if divider { Divider().padding(.leading, 20) }
            }
    }
}
