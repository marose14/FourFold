import SwiftUI

/// The items on a scanned receipt under the category each one is in, the unsorted ones first and the ones you get back
/// last. Tap an item to move it, correct it, split it or remove it, or drag it to another category.
struct ReceiptItemsView: View {
    let items: [PlacedItem]
    /// The expense categories to choose from.
    let categories: [MoneyCategory]
    /// The ones you just picked: shown first, also without items, so there is somewhere to drag them.
    let picked: [MoneyCategory]
    /// The accounts for items you get back. Empty when that can't be chosen.
    let owedAccounts: [Account]
    /// The one of them this expense uses.
    let owedAccount: Account?
    let currency: String
    var onMove: ([PlacedItem], ItemPlace) -> Void
    var onTotal: (Int) -> Void
    /// Adds, changes or removes items (see `[PlacedItem].edit`).
    var onEdit: ((inout [PlacedItem]) -> Void) -> Void
    /// Type what each of these categories gets, instead of sorting the items.
    var onTypeAmounts: ([MoneyCategory]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var addingCategory = false
    @State private var editing: ReceiptItemTask?
    /// The total while it is being typed.
    @State private var totalText = ""
    @State private var totalFocused = false
    /// The items a new category is being made for; they go there once the category is saved.
    @State private var needCategory: [PlacedItem] = []
    /// Every category that had items since this was opened. They keep their place, so nothing jumps while you drag.
    @State private var kept: [MoneyCategory] = []
    /// The item you tapped, with its choices open.
    @State private var tapped: PlacedItem?
    /// What was chosen there. It waits until the choices have closed, since only one thing can open at a time.
    @State private var afterChoices: (() -> Void)?
    /// The category an item is held over.
    @State private var target: UUID?

    /// The categories an item can go in: the sub-categories, or the top category when it has none.
    private var options: [MoneyCategory] {
        categories.grouped(.expense).filter { !$0.hasSubcategories }
    }

    /// The categories in use, the one with most money first.
    private var used: [MoneyCategory] {
        var seen: Set<UUID> = []
        return (items.parts.map(\.category) + items.compactMap(\.category)).filter { seen.insert($0.id).inserted }
    }

    private var shown: [MoneyCategory] {
        var seen: Set<UUID> = []
        return (picked + kept + used).filter { !$0.hasSubcategories && seen.insert($0.id).inserted }
    }

    /// The categories, and last the account for what you get back.
    private var places: [ItemPlace] {
        shown.map(ItemPlace.category) + (owedAccounts.isEmpty ? [] : [owedAccount].compactMap { $0 }.map(ItemPlace.owed))
    }

    /// There is another place to drag something to.
    private var canDrag: Bool { places.count > 1 || (!places.isEmpty && !items.unsorted.isEmpty) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                // Not a `List`: its rows can be dragged, but never take a drop.
                ScrollView {
                    VStack(spacing: Spacing.m) {
                        Text((canDrag ? L("Hold an item and drag it to a category, or tap it to change it.") : L("Tap an item to move it or change it."))
                             + L(" New categories are remembered, except for gifts."))
                            .font(AppFont.body)
                            .foregroundStyle(Theme.ink.opacity(0.6))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Spacing.s)
                        totalSection
                        if !items.unsorted.isEmpty { unsortedSection }
                        ForEach(places) { place in
                            section(place).id(place.id)
                        }
                        if shown.count > 1 {
                            card {
                                actionRow(L("Type the amounts instead")) {
                                    useTypedTotal()
                                    onTypeAmounts(shown)
                                    dismiss()
                                }
                            }
                        }
                    }
                    .padding(Spacing.m)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { kept = used }
                .onChange(of: used.map(\.id)) { kept = shown }
                .animation(.easeOut(duration: 0.25), value: items.map { [$0.id, $0.isOwed ? owedAccount?.id : $0.category?.id] })
                .background(Theme.background.ignoresSafeArea())
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if canDrag, !totalFocused {
                        categoryBar { id in withAnimation { scroll.scrollTo(id, anchor: .top) } }
                    }
                }
            }
            .navigationTitle("Items")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        useTypedTotal()
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $addingCategory) {
                CategoryEditor(kind: .expense)
            }
            .sheet(item: $editing) { task in
                ReceiptItemEditor(task: task, options: options, owedAccount: owedAccounts.isEmpty ? nil : owedAccount,
                                  currency: currency) { new in
                    switch task {
                    case .add: onEdit { $0 += new }
                    case .change(let item), .split(let item): onEdit { $0.replace(item, with: new) }
                    }
                }
            }
            .onChange(of: categories.map(\.id)) { old, _ in
                guard !needCategory.isEmpty, let new = options.first(where: { !old.contains($0.id) }) else { return }
                onMove(needCategory, .category(new))
                needCategory = []
            }
        }
    }

    /// The receipt total, in case it was read wrong.
    private var totalSection: some View {
        card {
            AmountRow(title: L("Total"), text: $totalText, currency: currency, isFocused: $totalFocused,
                      font: AppFont.uiFont(size: 20, weight: .semibold))
                .rowSpace()
            if items.itemsSum != items.totalMinor, items.itemsSum > 0 {
                line
                actionRow(L("Use what the items add up to: \(money(items.itemsSum))")) {
                    totalFocused = false
                    onTotal(items.itemsSum)
                }
            }
            line
            actionRow(L("Add item"), symbol: "plus") { start(.add) }
        }
        .onAppear { totalText = Money.editableString(items.totalMinor) }
        .onChange(of: items.totalMinor) { _, total in totalText = Money.editableString(total) }
        .onChange(of: totalFocused) { _, focused in if !focused { useTypedTotal() } }
    }

    /// The places, always in reach to drop an item on, also when the list is long. Tap one to go to it.
    private func categoryBar(onTap: @escaping (UUID) -> Void) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Spacing.xs) {
                ForEach(places) { place in
                    Button { onTap(place.id) } label: {
                        VStack(spacing: Spacing.xxs) {
                            SymbolBadge(symbol: place.symbol, colorHex: place.colorHex, size: 48)
                            Text(place.name)
                                .font(AppFont.caption)
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                        }
                        .frame(width: 84)
                        .padding(.vertical, Spacing.xs)
                        .background(Theme.ink.opacity(target == place.id ? 0.12 : 0),
                                    in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .dropDestination(for: String.self) { ids, _ in drop(ids, in: place) } isTargeted: { hover($0, place) }
                    .accessibilityHint("Shows the items in it")
                }
            }
            .padding(.horizontal, Spacing.s)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .defaultScrollAnchor(.center)
        .padding(.vertical, Spacing.xxs)
        .background(Theme.background.ignoresSafeArea())
        .overlay(alignment: .top) { Divider() }
        .animation(.easeOut(duration: 0.15), value: target)
    }

    /// `ids` are the dragged items (see `row`).
    private func drop(_ ids: [String], in place: ItemPlace) -> Bool {
        target = nil
        let moving = items.filter { ids.contains($0.id.uuidString) && !place.contains($0) }
        if !moving.isEmpty { onMove(moving, place) }
        return !moving.isEmpty
    }

    private func hover(_ isOver: Bool, _ place: ItemPlace) {
        if isOver { target = place.id } else if target == place.id { target = nil }
    }

    private func start(_ task: ReceiptItemTask) {
        useTypedTotal()
        totalFocused = false
        editing = task
    }

    private func remove(_ item: PlacedItem) {
        useTypedTotal()
        totalFocused = false
        if item.isDifference {
            onTotal(items.itemsSum)
        } else {
            onEdit { $0.replace(item, with: []) }
        }
    }

    private func useTypedTotal() {
        if let total = Money.parse(totalText), total > 0 {
            if total != items.totalMinor { onTotal(total) }
        } else {
            totalText = Money.editableString(items.totalMinor)
        }
    }

    private var unsortedSection: some View {
        let unsorted = items.unsorted
        return VStack(spacing: Spacing.xs) {
            header(L("Not sorted"), symbol: "questionmark", colorHex: Theme.beigeHex, amount: unsorted.totalMinor)
            card {
                rows(unsorted)
                if unsorted.count > 1 {
                    line
                    Menu {
                        categoryChoices(for: unsorted)
                    } label: {
                        Label("Put all of these in…", systemImage: "tray.and.arrow.down")
                            .font(AppFont.body)
                            .foregroundStyle(Theme.slate)
                            .rowSpace()
                    }
                }
            }
        }
    }

    /// A category (or the account for what you get back) and its items. An item can be dropped anywhere on it.
    private func section(_ place: ItemPlace) -> some View {
        let inside = items.filter(place.contains)
        var isOwed = false
        if case .owed = place { isOwed = true }
        return VStack(spacing: Spacing.xs) {
            header(place.name, symbol: place.symbol, colorHex: place.colorHex, amount: inside.totalMinor)
            card(tint: target == place.id ? Color(hex: place.colorHex).opacity(0.35) : .clear) {
                if inside.isEmpty {
                    Text(isOwed ? L("Drag what you get money back for here") : L("Drag items here"))
                        .font(AppFont.body)
                        .foregroundStyle(Theme.ink.opacity(0.4))
                        .rowSpace()
                } else {
                    rows(inside)
                }
            }
            if isOwed, owedAccounts.count > 1, !inside.isEmpty {
                Text("An expense can only use one of these accounts, so everything you get back goes here.")
                    .font(AppFont.caption)
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Self.inset)
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in drop(ids, in: place) } isTargeted: { hover($0, place) }
        .animation(.easeOut(duration: 0.15), value: target)
    }

    private func header(_ name: String, symbol: String, colorHex: String, amount: Int) -> some View {
        HStack(spacing: Spacing.xs) {
            SymbolBadge(symbol: symbol, colorHex: colorHex, size: 28)
            Text(name)
            Spacer()
            Text(money(amount))
                .monospacedDigit()
        }
        .font(AppFont.body)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Self.inset)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func rows(_ items: [PlacedItem]) -> some View {
        ForEach(items) { item in
            if item.id != items.first?.id { line }
            row(item)
        }
    }

    fileprivate static let inset: CGFloat = 20

    private func card(tint: Color = .clear, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .background(tint)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var line: some View { Divider().padding(.horizontal, Self.inset) }

    private func actionRow(_ title: String, symbol: String? = nil, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Group {
                if let symbol { Label(title, systemImage: symbol) } else { Text(title).multilineTextAlignment(.leading) }
            }
            .font(AppFont.body)
            .foregroundStyle(Theme.slate)
            .rowSpace()
        }
        .buttonStyle(.plain)
    }

    /// The menu for moving `moving`: a new category, an account for what you get back, or one of your categories.
    @ViewBuilder
    private func categoryChoices(for moving: [PlacedItem]) -> some View {
        Button("New category", systemImage: "plus") {
            needCategory = moving
            addingCategory = true
        }
        ForEach(owedAccounts) { account in
            Button { onMove(moving, .owed(account)) } label: {
                Label { Text(account.name) } icon: { Image(symbol: account.symbol) }
            }
        }
        Picker("Category", selection: Binding(get: { moving.first?.category?.id }, set: { id in
            if let category = options.first(where: { $0.id == id }) { onMove(moving, .category(category)) }
        })) {
            ForEach(options) { category in
                Label { Text(category.fullName) } icon: { Image(symbol: category.symbol) }.tag(Optional(category.id))
            }
        }
        .pickerStyle(.inline)
    }

    /// Tap for the choices, hold to drag. (A `Menu` would open when it is held, too.)
    private func row(_ item: PlacedItem) -> some View {
        // The difference isn't something bought, and a discount can't be shared out.
        let canSplit = !item.isDifference && item.amountMinor > 1
        let canRemove = items.canRemove(item)
        return Button { tapped = item } label: {
            HStack(spacing: Spacing.s) {
                Text(item.name)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Spacing.xs)
                Text(money(item.amountMinor))
                    .monospacedDigit()
                Image(systemName: "chevron.up.chevron.down")
                    .font(AppFont.icon(12, weight: .regular))
                    .foregroundStyle(Theme.ink.opacity(0.4))
                    .accessibilityHidden(true)
            }
            .font(AppFont.body)
            .foregroundStyle(Theme.ink)
            .rowSpace()
        }
        .buttonStyle(.plain)
        .popover(isPresented: Binding(get: { tapped?.id == item.id }, set: { if !$0, tapped?.id == item.id { tapped = nil } })) {
            choices(for: item, canSplit: canSplit, canRemove: canRemove)
                .presentationCompactAdaptation(.popover)
                .onDisappear {
                    afterChoices?()
                    afterChoices = nil
                }
        }
        .draggable(item.id.uuidString) {
            // Small, so you can see where it is going.
            Text(item.name)
                .font(AppFont.body)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.xs)
                .background(Color.white, in: Capsule())
        }
        .accessibilityHint("Move, change, split or remove")
    }

    private func choices(for item: PlacedItem, canSplit: Bool, canRemove: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    if !item.isDifference {
                        action(L("Change"), symbol: "pencil") { start(.change(item)) }
                    }
                    if canSplit {
                        action(L("Split"), symbol: "arrow.triangle.branch") { start(.split(item)) }
                    }
                    action(L("Remove"), symbol: "trash", tint: .red) { remove(item) }
                        .disabled(!canRemove)
                        .opacity(canRemove ? 1 : 0.4)
                }
                Divider().padding(.vertical, Spacing.xxs)
                choice(L("New category"), symbol: "plus") {
                    needCategory = [item]
                    addingCategory = true
                }
                Divider().padding(.vertical, Spacing.xxs)
                if !owedAccounts.isEmpty {
                    ForEach(owedAccounts) { account in
                        let isOn = item.isOwed && account.id == owedAccount?.id
                        choice(account.name, symbol: account.symbol, isOn: isOn) {
                            if !isOn { onMove([item], .owed(account)) }
                        }
                    }
                    Divider().padding(.vertical, Spacing.xxs)
                }
                ForEach(options) { category in
                    let isOn = ItemPlace.category(category).contains(item)
                    choice(category.fullName, symbol: category.symbol, isOn: isOn) {
                        if !isOn { onMove([item], .category(category)) }
                    }
                }
            }
            .padding(Spacing.s)
        }
        .frame(width: 290)
        .frame(maxHeight: 460)
    }

    private func action(_ title: String, symbol: String, tint: Color = Theme.ink, _ run: @escaping () -> Void) -> some View {
        Button { choose(run) } label: {
            VStack(spacing: Spacing.xxs) {
                Image(systemName: symbol).font(AppFont.icon(18, weight: .regular)).frame(height: 24)
                Text(title).font(AppFont.caption)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func choice(_ title: String, symbol: String, isOn: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button { choose(run) } label: {
            HStack(spacing: Spacing.s) {
                Image(symbol: symbol)
                    .font(AppFont.icon(16, weight: .regular))
                    .foregroundStyle(Theme.slate)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(title)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").font(AppFont.icon(14, weight: .semibold)) }
            }
            .font(AppFont.body)
            .foregroundStyle(Theme.ink)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func choose(_ run: @escaping () -> Void) {
        afterChoices = run
        tapped = nil
    }

    private func money(_ amount: Int) -> String { Money.format(amount, currency: currency, decimals: true) }
}

private extension View {
    /// The room a row has in a card. All of it can be tapped.
    func rowSpace() -> some View {
        frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(.horizontal, ReceiptItemsView.inset)
            .contentShape(Rectangle())
    }
}
