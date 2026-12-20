import SwiftUI

// The gift bucket, drawn: a little pail with a handle and a heart on the front, filled with
// a gently moving rose-coloured liquid up to how much is left to give. Small hearts drift up
// through it. Used on the Accounts page and at the top of the bucket screen.

/// How full the bucket looks: what is left, out of what is left plus what was given this year.
/// A bucket nobody has given from yet is full; one that has been emptied is empty.
enum GiftBucketLevel {
    static func fill(left: Int, givenThisYear: Int) -> Double {
        guard left > 0 else { return 0 }
        let whole = left + max(givenThisYear, 0)
        return min(max(Double(left) / Double(whole), 0.08), 1)
    }
}

/// The drawn bucket. `fill` is 0…1.
struct GiftBucket: View {
    var fill: Double
    var height: CGFloat = 110

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let liquidTop = Color(hex: "E9AFBA")
    private static let liquidBottom = Color(hex: "C98E9B")

    var body: some View {
        let width = height * 0.95
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .bottom) {
                // The handle, behind the bucket.
                BucketHandle()
                    .stroke(Theme.slate.opacity(0.75), style: StrokeStyle(lineWidth: height * 0.035, lineCap: .round))
                    .frame(width: width * 0.86, height: height * 0.42)
                    .offset(y: -height * 0.66)

                ZStack {
                    BucketBody()
                        .fill(.white)
                    // The liquid, clipped to the bucket.
                    Wave(level: fill, phase: time * 1.6, amplitude: height * 0.025)
                        .fill(LinearGradient(colors: [Self.liquidTop, Self.liquidBottom],
                                             startPoint: .top, endPoint: .bottom))
                        .clipShape(BucketBody())
                    Wave(level: fill, phase: time * 1.1 + 1.4, amplitude: height * 0.018)
                        .fill(Self.liquidTop.opacity(0.45))
                        .clipShape(BucketBody())
                    if fill > 0.05 {
                        hearts(time: time, size: CGSize(width: width, height: height * 0.78))
                            .clipShape(BucketBody())
                    }
                    // A heart on the front: rose on the white bucket, white once the liquid covers it.
                    let covered = fill > 0.5
                    Image(systemName: "heart.fill")
                        .font(.system(size: height * 0.2, weight: .bold))
                        .foregroundStyle(covered ? Color.white.opacity(0.95) : Self.liquidBottom)
                        .shadow(color: covered ? Self.liquidBottom.opacity(0.5) : .clear, radius: 2)
                        .offset(y: height * 0.04)
                    BucketBody()
                        .stroke(Theme.slate, lineWidth: height * 0.03)
                }
                .frame(width: width, height: height * 0.78)

                // The rim.
                Capsule()
                    .fill(Theme.slate)
                    .frame(width: width * 1.06, height: height * 0.07)
                    .offset(y: -height * 0.75)
            }
            .frame(width: width * 1.06, height: height)
        }
        .accessibilityHidden(true)
    }

    /// A few small hearts rising through the liquid and fading out at its surface.
    private func hearts(time: TimeInterval, size: CGSize) -> some View {
        let surface = size.height * (1 - fill)
        return ZStack {
            ForEach(0..<4, id: \.self) { i in
                let progress = (time * 0.18 + Double(i) * 0.27).truncatingRemainder(dividingBy: 1)
                let y = size.height - progress * (size.height - surface)
                let x = size.width * (0.25 + 0.17 * Double(i)) + sin(time * 1.3 + Double(i)) * size.width * 0.03
                Image(systemName: "heart.fill")
                    .font(.system(size: size.height * (0.07 + 0.02 * Double(i % 2))))
                    .foregroundStyle(.white.opacity(0.75 * (1 - progress)))
                    .position(x: x, y: y)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The pail: wider at the top, with rounded bottom corners.
struct BucketBody: Shape {
    func path(in rect: CGRect) -> Path {
        let inset = rect.width * 0.13
        let corner = rect.width * 0.12
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY - corner))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - inset - corner, y: rect.maxY),
                          control: CGPoint(x: rect.maxX - inset, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + inset + corner, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + inset, y: rect.maxY - corner),
                          control: CGPoint(x: rect.minX + inset, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The handle: an arch over the bucket.
struct BucketHandle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                      control1: CGPoint(x: rect.minX, y: rect.minY - rect.height * 0.3),
                      control2: CGPoint(x: rect.maxX, y: rect.minY - rect.height * 0.3))
        return path
    }
}

/// Liquid up to `level` (0…1 of the height), with a moving wavy surface.
struct Wave: Shape {
    var level: Double
    var phase: Double
    var amplitude: CGFloat

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard level > 0 else { return Path() }
        let surface = rect.maxY - rect.height * level
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: surface))
        let steps = 40
        for step in 0...steps {
            let x = rect.minX + rect.width * CGFloat(step) / CGFloat(steps)
            let angle = Double(step) / Double(steps) * .pi * 2 + phase
            path.addLine(to: CGPoint(x: x, y: surface + CGFloat(sin(angle)) * amplitude))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The gift bucket on the Accounts page: the bucket and what is left to give (tap for the rest).
struct GiftBucketCard: View {
    let left: Int
    let setAsideThisYear: Int
    let givenThisYear: Int

    var body: some View {
        HStack(spacing: Spacing.l) {
            GiftBucket(fill: GiftBucketLevel.fill(left: left, givenThisYear: givenThisYear), height: 96)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("GIFT BUCKET")
                    .font(AppFont.caption)
                    .tracking(Tracking.caps)
                    .foregroundStyle(Theme.ink.opacity(0.6))
                Text(Money.format(left))
                    .font(AppFont.largeValue)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(AppFont.icon(13, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.3))
        }
        .padding(Spacing.m)
        .padding(.top, Spacing.xs)
        .background(
            LinearGradient(colors: [Color(hex: "FBEFF1"), Color(hex: "F3E2E6")], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Gift bucket: \(Money.format(left)) left to give")
    }
}

#Preview {
    VStack(spacing: 30) {
        GiftBucket(fill: 0.7, height: 180)
        GiftBucketCard(left: 1_582_600, setAsideThisYear: 4_830_000, givenThisYear: 3_250_000)
    }
    .padding()
    .background(Theme.background)
}
