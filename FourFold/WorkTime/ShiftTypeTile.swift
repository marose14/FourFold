import SwiftUI

/// A shift type as a tile: its icon, name and colour, and what it pays when `hourlyMinor` is given.
struct ShiftTypeTile: View {
    /// nil: a shift without a type, which is just a "Shift".
    let type: ShiftType?
    var hourlyMinor: Int? = nil
    /// Whether a shift without a type has the closing addition, which decides its icon.
    var hasClosing = false
    var isSelected = false

    var body: some View {
        let hex = type?.colorHex ?? Theme.beigeHex
        IconTile(symbol: WorkTime.symbol(for: type, hasClosing: type?.hasClosing ?? hasClosing), title: type?.name ?? L("Shift"),
                 subtitle: hourlyMinor.map { L("\(WorkTime.money($0)) an hour") }, tint: Color(hex: hex),
                 foreground: Theme.inkOrWhite(on: hex), isSelected: isSelected)
    }
}
