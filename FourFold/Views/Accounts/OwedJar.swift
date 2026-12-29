import SwiftUI

// The jar for money others owe you, drawn as a sibling of the gift bucket (see `GiftBucket`): the same outline and
// size, but with coins in it, in the account's own colour. It empties as you are paid back.

/// The drawn jar. `fill` is 0…1.
struct OwedJar: View {
    var fill: Double
    /// The account's colour, for the label on the front.
    var tint: Color
    var height: CGFloat = 96

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let coin = Color(hex: "EBCB95")
    static let coinEdge = Color(hex: "C99F62")

    private var width: CGFloat { height * 0.8 }
    private var bodyHeight: CGFloat { height * 0.86 }
    private var coinSize: CGFloat { width * 0.23 }

    var body: some View {
        let coins = Self.coins(fill: fill, in: CGSize(width: width, height: bodyHeight), size: coinSize)

        ZStack(alignment: .bottom) {
            ZStack {
                JarBody()
                    .fill(.white)
                ZStack {
                    if let top = coins.map(\.y).min(), !reduceMotion {
                        fallingCoin(to: top)
                    }
                    ForEach(Array(coins.enumerated()), id: \.offset) { _, place in
                        Coin(size: coinSize).position(place)
                    }
                }
                .clipShape(JarBody())
                // The label on the front.
                Circle()
                    .fill(.white)
                    .overlay { Circle().stroke(tint, lineWidth: height * 0.02) }
                    .overlay {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: height * 0.16, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                    .frame(width: height * 0.38, height: height * 0.38)
                    .offset(y: height * 0.09)
                JarBody()
                    .stroke(Theme.slate, lineWidth: height * 0.03)
            }
            .frame(width: width, height: bodyHeight)

            // The rim.
            Capsule()
                .fill(Theme.slate)
                .frame(width: width * 0.86, height: height * 0.07)
                .offset(y: -(bodyHeight - height * 0.035))
        }
        .offset(y: -height * 0.08)   // stands as high as the bucket
        // As wide as the gift bucket, so the text of the two cards lines up.
        .frame(width: height * 0.95 * 1.06, height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }

    /// Now and then another coin drops onto the pile.
    private func fallingCoin(to top: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let round = (time / 3.5).rounded(.down)
            // The fall takes the first part of each round; then it is hidden behind the pile.
            let fall = min((time / 3.5 - round) / 0.25, 1)
            let start = -coinSize
            Coin(size: coinSize)
                .position(x: width * (0.36 + 0.14 * round.truncatingRemainder(dividingBy: 3)),
                          y: start + (top - start) * fall * fall)
                .opacity(fall < 1 ? 1 : 0)
        }
    }

    /// Where the coins lie: rows from the bottom up, every other one shifted half a coin.
    static func coins(fill: Double, in space: CGSize, size: CGFloat) -> [CGPoint] {
        guard fill > 0 else { return [] }
        let rowHeight = size * 0.8
        let rows = max(Int((Double((space.height * 0.86) / rowHeight) * min(fill, 1)).rounded()), 1)
        return (0..<rows).flatMap { row in
            let count = row.isMultiple(of: 2) ? 4 : 5
            return (0..<count).map { i in
                CGPoint(x: space.width / 2 + (CGFloat(i) - CGFloat(count - 1) / 2) * size,
                        y: space.height - size * 0.55 - CGFloat(row) * rowHeight)
            }
        }
    }
}

private struct Coin: View {
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(OwedJar.coin)
            .overlay { Circle().strokeBorder(OwedJar.coinEdge, lineWidth: size * 0.08) }
            .overlay { Circle().stroke(OwedJar.coinEdge.opacity(0.45), lineWidth: size * 0.05).padding(size * 0.24) }
            .frame(width: size, height: size)
    }
}

/// A jar: a short neck, round shoulders and rounded bottom corners.
struct JarBody: Shape {
    func path(in rect: CGRect) -> Path {
        let neck = rect.width * 0.12
        let neckHeight = rect.height * 0.08
        let shoulder = rect.height * 0.16
        let corner = rect.width * 0.18
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + neck, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - neck, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - neck, y: rect.minY + neckHeight))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + neckHeight + shoulder),
                          control: CGPoint(x: rect.maxX, y: rect.minY + neckHeight))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - corner))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - corner, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + corner, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - corner), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + neckHeight + shoulder))
        path.addQuadCurve(to: CGPoint(x: rect.minX + neck, y: rect.minY + neckHeight),
                          control: CGPoint(x: rect.minX, y: rect.minY + neckHeight))
        path.closeSubpath()
        return path
    }
}

/// An account for money others owe you, on the Accounts page below the gift bucket and laid out like it.
struct OwedCard: View {
    let account: Account
    /// Given by the page, as the card isn't told when a transaction is added to the account.
    let balance: Int
    /// With what is still owed, it says how full the jar is.
    let paidBackThisYear: Int

    var body: some View {
        let tint = Color(hex: account.colorHex)
        let shape = RoundedRectangle(cornerRadius: Radius.box, style: .continuous)

        HStack(spacing: Spacing.l) {
            OwedJar(fill: GiftBucketLevel.fill(left: balance, givenThisYear: paidBackThisYear), tint: tint)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(account.name.uppercased())
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(Money.format(balance, currency: account.currencyCode))
                    .font(AppFont.largeValue)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(AppFont.icon(13, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.3))
        }
        .padding(Spacing.m)
        .padding(.top, Spacing.xs)
        .background {
            shape.fill(.white)
            shape.fill(LinearGradient(colors: [tint.opacity(0.14), tint.opacity(0.28)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .opacity(account.isArchived ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(account.name), \(Money.format(balance, currency: account.currencyCode))")
    }
}

#Preview {
    HStack(spacing: 20) {
        OwedJar(fill: 0, tint: Color(hex: "8587B0"))
        OwedJar(fill: 0.4, tint: Color(hex: "8587B0"))
        OwedJar(fill: 1, tint: Color(hex: "8587B0"))
    }
    .padding()
    .background(Theme.background)
}
