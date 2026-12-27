import SwiftUI

/// A page of a tear-off calendar: a few letters on a dark strip, and large numbers under it.
private struct Leaf: View {
    let title: String
    let value: String
    var valueSize: CGFloat = 32
    var width: CGFloat = 68
    /// Between the rings it hangs from.
    var ringGap: CGFloat = 26

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 0) {
            Text(title.uppercased())
                .font(.system(size: 13, weight: .bold))
                .tracking(Tracking.caps)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(Theme.slate)
            Text(value)
                .font(.system(size: valueSize, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, Spacing.xxs)
                .foregroundStyle(Theme.ink)
                .frame(maxHeight: .infinity)
        }
        .frame(width: width, height: 72)
        .background(.white)
        .clipShape(shape)
        .overlay(alignment: .top) {
            HStack(spacing: ringGap) {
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

/// A date as a page of a tear-off calendar: the month on the strip, the day under it.
struct DateLeaf: View {
    let date: Date

    var body: some View {
        // Norwegian shortens with a full stop ("des.").
        Leaf(title: date.text(.dateTime.month(.abbreviated)).replacingOccurrences(of: ".", with: ""),
             value: "\(Calendar.current.component(.day, from: date))")
    }
}

/// A time of day drawn like a `DateLeaf`, e.g. "START" over "09:00".
struct TimeLeaf: View {
    let title: String
    /// As the phone writes the time.
    let time: String

    var body: some View {
        Leaf(title: title, value: time, valueSize: 28, width: 104, ringGap: 58)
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
