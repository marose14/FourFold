import Foundation
import Observation

/// The languages the app can be shown in. The texts are in `Localizable.xcstrings`.
enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case norwegian = "nb"

    var id: String { rawValue }

    /// Each language in its own words, so you can always find your way back.
    var title: String { self == .english ? "English" : "Norsk" }

    /// The language with this phone's region, so dates and numbers follow the region as before.
    fileprivate var locale: Locale {
        var parts = Locale.Components(locale: .current)
        parts.languageComponents = Locale.Language.Components(languageCode: Locale.LanguageCode(rawValue),
                                                              region: Locale.current.region)
        return Locale(components: parts)
    }

    fileprivate init(code: String) {
        self = ["nb", "nn", "no"].contains(String(code.prefix(2))) ? .norwegian : .english
    }
}

/// The language chosen in the menu. Pages that show text from `L` are drawn again when it changes.
@Observable
final class LanguageSetting: @unchecked Sendable {
    static let shared = LanguageSetting()

    private(set) var current: AppLanguage
    private(set) var locale: Locale

    /// iOS keeps an app's own language here (also when it is changed in the phone's Settings).
    /// It decides the language of what iOS itself shows, like the photo picker, from the next start.
    @ObservationIgnored private static let systemKey = "AppleLanguages"
    /// Tells the share extension, which can't see the app's own settings.
    @ObservationIgnored private static let sharedKey = "language"
    @ObservationIgnored private static let isExtension = Bundle.main.bundlePath.hasSuffix(".appex")

    private init() {
        let language: AppLanguage
        if Self.isExtension {
            language = AppLanguage(code: UserDefaults(suiteName: SharedReceipts.groupID)?.string(forKey: Self.sharedKey) ?? "en")
        } else {
            let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) } ?? [:]
            if let chosen = (own[Self.systemKey] as? [String])?.first {
                language = AppLanguage(code: chosen)
            } else if own["hasSeededDefaults"] as? Bool == true {
                language = .english     // used before there was a choice
            } else {
                language = AppLanguage(code: Locale.preferredLanguages.first ?? "en")
            }
        }
        current = language
        locale = language.locale
        if !Self.isExtension { save() }
    }

    func choose(_ language: AppLanguage) {
        current = language
        locale = language.locale
        save()
    }

    private func save() {
        UserDefaults.standard.set([current.rawValue], forKey: Self.systemKey)
        UserDefaults(suiteName: SharedReceipts.groupID)?.set(current.rawValue, forKey: Self.sharedKey)
    }

    /// The phone's calendar with the names of months and days in the chosen language.
    var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar
    }
}

/// A text in the chosen language, for text that isn't written directly in a SwiftUI view
/// (`Text("…")`, `Button("…")` and the like find their translation themselves).
func L(_ text: LocalizedStringResource) -> String {
    var text = text
    text.locale = LanguageSetting.shared.locale
    return String(localized: text)
}

extension Date {
    /// The date written in the chosen language.
    func text(_ style: Date.FormatStyle) -> String { formatted(style.locale(LanguageSetting.shared.locale)) }

    /// The same with a capital first letter: Norwegian writes "desember 2026", which looks wrong as a heading.
    func heading(_ style: Date.FormatStyle) -> String {
        let text = text(style)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

extension Double {
    func text(_ style: FloatingPointFormatStyle<Double>.Percent) -> String { formatted(style.locale(LanguageSetting.shared.locale)) }
    func text(_ style: FloatingPointFormatStyle<Double>) -> String { formatted(style.locale(LanguageSetting.shared.locale)) }
}
