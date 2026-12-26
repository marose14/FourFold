import SwiftUI

/// A date drawn as a page of a tear-off calendar: the month on a dark strip, the day in large numbers under it.
struct DateLeaf: View {
    let date: Date

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 0) {
            // Norwegian shortens with a full stop ("des.").
            Text(date.text(.dateTime.month(.abbreviated)).replacingOccurrences(of: ".", with: "").uppercased())
                .font(.system(size: 13, weight: .bold))
                .tracking(Tracking.caps)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(Theme.slate)
            Text("\(Calendar.current.component(.day, from: date))")
                .font(.system(size: 32, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .frame(maxHeight: .infinity)
        }
        .frame(width: 68, height: 72)
        .background(.white)
        .clipShape(shape)
        .overlay(alignment: .top) {
            // The rings it hangs from.
            HStack(spacing: 26) {
                ring
                ring
            }
            .offset(y: -5)
        }
        .shadow(color: Theme.ink.opacity(0.14), radius: 8, y: 3)
        .accessibilityHidden(true)
    }

    private var ring: some View {
        Capsule()
            .fill(Theme.slateLight)
            .frame(width: 5, height: 11)
    }
}

/// A `DateLeaf` with two lines next to it, e.g. "Saturday" over "December 2026".
struct DateBadge: View {
    let date: Date
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: Spacing.m) {
            DateLeaf(date: date)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.title)
                Text(subtitle)
                    .font(AppFont.body)
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
            .multilineTextAlignment(.leading)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Spacing.screen)
        .contentShape(Rectangle())
    }
}
