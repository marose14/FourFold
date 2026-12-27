import SwiftUI

extension Color {
    /// Color from a hex string like "56656F" or "#56656F".
    init(hex: String) {
        let rgb = RGB(hex: hex)
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}

// MARK: - Colors
//
// The one place to change the app's colours. The names in brackets are the
// variables in the Figma file, so design and code use the same words.

enum Theme {
    static let ink = Color(hex: "1C1C1E")              // text and icons
    static let beigeHex = "DBD3C9"
    static let beige = Color(hex: beigeHex)            // [Beige] boxes, big "+" button
    static let slate = Color(hex: "546A76")            // [Gray-dark] selected tab, active dot
    static let slateLight = Color(hex: "88A0A8")       // [Gray-Light] unselected tabs
    static let green = Color(hex: "B4CEB3")            // [Green] money you have
    static let pink = Color(hex: "FAD4D8")             // [Pink] money you owe

    /// The green of money coming in, e.g. the INCOME button.
    static var assetTile: Color { green }
    /// The pink of money going out, e.g. the EXPENSE button.
    static var liabilityTile: Color { pink }
    /// Boxes in the giving split (GIVE AWAY %, salary / give away amounts).
    static var givingBox: Color { slateLight }

    static let expenseArc = Color(hex: "CDB4B8")       // dusty pink
    static let expenseText = Color(hex: "D1B0B5")
    static let incomeArc = Color(hex: "9BAA92")        // sage green
    static let incomeText = Color(hex: "9BAA92")
    /// Small text that must be read on the light background: a warning ("kr 12 too much")
    /// and an all-good message ("Adds up ✓"). Darker versions of the pink and sage.
    static let warningText = Color(hex: "A3596A")
    static let okText = Color(hex: "5C7253")
    /// [Orange] The "You have 4 bills due!" warning on the home screen; a soft peach.
    static let warningBox = Color(hex: "FAD9B4")
    /// Lines in the "Last 12 months" chart: the same colours as the arcs.
    static var incomeChart: Color { incomeArc }
    static var expenseChart: Color { expenseArc }
    /// [Orange] The budget line in the "Last 12 months" chart: a soft orange that sits with the dusty pink and sage.
    static let budgetChart = Color(hex: "E39A5B")

    static var background: LinearGradient {
        LinearGradient(colors: [Color(hex: "FFFCFA"), Color(hex: "FBF1F3"), Color(hex: "F2EEF4")],
                       startPoint: .topLeading,
                       endPoint: .bottomTrailing)
    }

    /// Soft colors for categories and accounts.
    static let palette: [String] = [
        "CDB4B8", "9BAA92", "8A9EA8", "D9B98C", "B7A6C9", "A7C4C2",
        "E3A59B", "C9C08F", "9DB4D3", "D6A6C4", "56656F", "BFAE9F"
    ]

    /// The app's own symbols, drawn in Assets: Apple has no toilet roll, church, whisk and so on,
    /// and its motorcycle and helmet are missing on iOS 17.
    static let toiletRollSymbol = "toiletroll.fill"
    static let motorcycleSymbol = "motorcycle.fill"
    static let helmetSymbol = "helmet.fill"
    static let ownSymbols: Set<String> = [
        toiletRollSymbol, motorcycleSymbol, helmetSymbol,
        "latteart.fill", "church.fill", "neighborhood.fill", "pen.fill", "makeupbrush.fill", "scarf.fill",
        "christmastree.fill", "rafflepaddle.fill", "hand.heart.fill", "pillow.fill", "whisk.fill", "towel.fill",
        "pottedplant.fill", "mop.fill", "frog.fill"
    ]

    /// Commonly useful symbols for categories.
    static let categorySymbols: [String] = [
        "house.fill", "cart.fill", "fork.knife", "car.fill", motorcycleSymbol, helmetSymbol,
        "bus.fill", "fuelpump.fill", "parkingsign.circle.fill",
        "bolt.fill", "wifi", "iphone", "cross.case.fill", "pills.fill", "bag.fill",
        "tshirt.fill", "gift.fill", "heart.fill", "pawprint.fill", "frog.fill", "figure.run", "gamecontroller.fill",
        "film.fill", "theatermasks.fill", "music.note", "book.fill", "graduationcap.fill", "airplane", "bed.double.fill",
        "wrench.and.screwdriver.fill", "doc.text.fill", "percent", "briefcase.fill", "banknote.fill", "plus.circle.fill",
        "arrow.uturn.backward.circle.fill", "ellipsis.circle.fill", "tag.fill", "leaf.fill", "cup.and.saucer.fill", "sparkles",
        "carrot.fill", "popcorn.fill", toiletRollSymbol, "sofa.fill", "key.fill", "questionmark.circle.fill",
        "backpack.fill", "bubbles.and.sparkles.fill",
        "neighborhood.fill", "church.fill", "hand.heart.fill", "rafflepaddle.fill", "christmastree.fill", "balloon.fill", "teddybear.fill",
        "latteart.fill", "whisk.fill", "pillow.fill", "towel.fill", "mop.fill", "pottedplant.fill",
        "lightbulb.fill", "poweroutlet.type.f.square.fill", "battery.100percent", "shippingbox.fill", "scarf.fill", "eye.fill",
        "makeupbrush.fill", "paintbrush.fill", "pen.fill"
    ]
}

// MARK: - Readable text on a coloured background

extension Theme {
    /// Contrast needed for small text (WCAG AA is 4.5 : 1).
    static let minimumTextContrast: Double = 4.5

    /// Black text and icons, or white where the background is too dark for black.
    static func inkOrWhite(on backgroundHex: String) -> Color {
        let background = RGB(hex: backgroundHex)
        return RGB(hex: "1C1C1E").contrast(with: background) >= minimumTextContrast ? ink : .white
    }

    /// The same hue as `backgroundHex`, darkened just enough that text on it is easy to read.
    /// Used for category names inside coloured circles.
    /// On colours too dark for that, it returns a light tint of the same hue instead.
    static func readableText(on backgroundHex: String) -> Color {
        let background = RGB(hex: backgroundHex)

        // Step down in brightness, keeping the colour's hue, until the contrast is good enough.
        var dark = background
        for _ in 0..<40 where dark.contrast(with: background) < minimumTextContrast {
            dark = dark.scaled(by: 0.9)
        }
        if dark.contrast(with: background) >= minimumTextContrast { return dark.color }

        // Too dark a background: mix towards white instead.
        var light = background
        for step in 1...20 where light.contrast(with: background) < minimumTextContrast {
            light = background.mixed(with: RGB(r: 1, g: 1, b: 1), amount: Double(step) / 20)
        }
        return light.color
    }
}

/// A colour as plain numbers, for contrast calculations.
struct RGB {
    var r: Double, g: Double, b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r; self.g = g; self.b = b
    }

    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        guard cleaned.count == 6 else { self.init(r: 0.5, g: 0.5, b: 0.5); return }
        self.init(r: Double((value >> 16) & 0xFF) / 255,
                  g: Double((value >> 8) & 0xFF) / 255,
                  b: Double(value & 0xFF) / 255)
    }

    var color: Color { Color(red: r, green: g, blue: b) }

    func scaled(by factor: Double) -> RGB {
        RGB(r: r * factor, g: g * factor, b: b * factor)
    }

    /// "9BAA92"
    var hex: String {
        func byte(_ c: Double) -> Int { Int((min(max(c, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// `amount` 0 keeps this colour, 1 gives `other`.
    func mixed(with other: RGB, amount: Double) -> RGB {
        RGB(r: r + (other.r - r) * amount,
            g: g + (other.g - g) * amount,
            b: b + (other.b - b) * amount)
    }

    /// Relative luminance as defined by WCAG.
    var luminance: Double {
        func channel(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

// MARK: - Fonts
//
// Every text style in the app. To switch the whole app to Inter (used in Figma):
// add the Inter .ttf files to the project, list them under "Fonts provided by
// application" in the target's Info, and set `customFamily = "Inter"`.

enum AppFont {
    /// nil = the iOS system font (SF Pro).
    static let customFamily: String? = nil

    /// The amount on the summary screen ("4 306,37 kr") and the amount input.
    static let display = make(size: 44, weight: .regular)
    /// The headline of the welcome screen.
    static let welcome = make(size: 34, weight: .semibold)
    /// Titles of step screens ("PRICE", "DATE").
    static let stepTitle = make(size: 26, weight: .regular)
    /// Medium text, e.g. the date on the summary screen.
    static let title = make(size: 22, weight: .regular)
    /// Text on large buttons ("EXPENSE").
    static let button = make(size: 20, weight: .regular)
    /// Text on the main action button ("SAVE").
    static let primaryButton = make(size: 24, weight: .bold)
    /// Big numbers, e.g. the total at the top of Accounts.
    static let largeValue = make(size: 28, weight: .semibold)
    /// Screen titles and section headers ("DEBIT", "SAVINGS").
    static let sectionTitle = make(size: 20, weight: .regular)
    /// Values inside stat boxes ("3 460").
    static let value = make(size: 20, weight: .regular)
    /// Labels above values ("Given this year").
    static let label = make(size: 17, weight: .regular)
    /// Normal text.
    static let body = make(size: 17, weight: .regular)
    /// Small uppercase captions, e.g. account names on tiles.
    static let tileTitle = make(size: 11, weight: .medium)
    /// Names inside category circles.
    static let circleTitle = make(size: 11, weight: .semibold)
    /// Small text under tile titles, e.g. balances.
    static let tileSubtitle = make(size: 11, weight: .regular)
    /// Small uppercase captions ("TOTAL").
    static let caption = make(size: 13, weight: .medium)
    /// Amounts at the sides of a home-page gauge ("kr 21 426").
    static let gaugeValue = make(size: 22, weight: .semibold)
    /// Page titles on the home pages ("THIS MONTH").
    static let pageTitle = make(size: 20, weight: .regular)

    /// Font for SF Symbols / icons of a given size.
    static func icon(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight)
    }

    private static func make(size: CGFloat, weight: Font.Weight) -> Font {
        if let customFamily {
            return .custom("\(customFamily)-\(weightSuffix(weight))", size: size)
        }
        return .system(size: size, weight: weight)
    }

    private static func weightSuffix(_ weight: Font.Weight) -> String {
        switch weight {
        case .bold: return "Bold"
        case .semibold: return "SemiBold"
        case .medium: return "Medium"
        default: return "Regular"
        }
    }
}

/// Letter spacing for uppercase titles.
enum Tracking {
    static let caps: CGFloat = 1
}

// MARK: - Sizes

/// Spacing scale. Use these instead of raw numbers so screens stay in step.
enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32

    /// Left/right margin of a screen.
    static let screen: CGFloat = 24
    /// Gap between tiles in a grid.
    static let tileGap: CGFloat = 14
}

enum Radius {
    static let tile: CGFloat = 20
    static let box: CGFloat = 20
}

/// Fixed sizes of components.
enum Size {
    static let tileHeight: CGFloat = 92
    static let tileIcon: CGFloat = 30
    /// Largest size of a category circle (it shrinks on narrow phones).
    static let circleTile: CGFloat = 110
    static let circleIcon: CGFloat = 34
    static let statBoxHeight: CGFloat = 57
    /// Smaller value boxes, e.g. GIVE AWAY 10% and the salary / give away split.
    static let pillHeight: CGFloat = 47
    static let pillWidth: CGFloat = 140
    /// Large choice buttons, e.g. EXPENSE / INCOME.
    static let choiceButtonHeight: CGFloat = 121
    /// Main action buttons, e.g. SAVE.
    static let primaryButtonHeight: CGFloat = 57
    /// Widest a button gets on big screens.
    static let buttonMaxWidth: CGFloat = 320
    /// Width of the progress bar at the bottom of step screens.
    static let progressWidth: CGFloat = 250
    static let progressHeight: CGFloat = 3
    /// Border around a selected tile.
    static let selectionBorder: CGFloat = 2.5
    static let toolbarIcon: CGFloat = 28
    /// Minimum tap target (Apple recommends 44).
    static let tapTarget: CGFloat = 48
    /// Largest size of the ring gauges on the home pages (they shrink to fit smaller phones).
    static let gaugeMax: CGFloat = 300
    /// Largest size of the pie on the home page.
    static let pieMax: CGFloat = 280
    /// Line width of the ring on the home pages ("This month", "Left to give").
    static let gaugeLine: CGFloat = 14
}
