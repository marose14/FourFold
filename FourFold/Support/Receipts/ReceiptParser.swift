import Foundation

/// One thing that was bought, with its discount taken off and its deposit (pant) added.
struct ReceiptItem: Equatable {
    /// As it is printed, e.g. "TINE HELMELK 1L".
    var name: String
    /// Negative for a discount on the whole purchase, or returned bottles.
    var amountMinor: Int
}

/// What was found on a receipt. Anything that could not be read is nil.
struct ReceiptInfo: Equatable {
    /// All the text, line by line.
    var lines: [String] = []
    var totalMinor: Int?
    /// The day of the purchase (start of that day).
    var date: Date?
    /// The shop, e.g. "Rema 1000".
    var merchant: String?
    /// Set when the receipt is clearly in another currency than Norwegian kroner, e.g. "EUR".
    var foreignCurrency: String?
    /// The things that were bought, in the order they are printed.
    var items: [ReceiptItem] = []

    var foundNothing: Bool { totalMinor == nil && date == nil && merchant == nil && items.isEmpty }
}

/// Finds the total, the date, the shop and the items in the text of a receipt.
/// Made for Norwegian receipts; also knows the usual English, Swedish and Danish words.
enum ReceiptParser {
    static func parse(lines: [String], now: Date = .now) -> ReceiptInfo {
        let items = items(in: lines)
        return ReceiptInfo(lines: lines,
                    totalMinor: total(in: lines, itemsSum: items.count > 1 ? items.reduce(0) { $0 + $1.amountMinor } : nil),
                    date: date(in: lines, now: now),
                    merchant: merchant(in: lines),
                    foreignCurrency: foreignCurrency(in: lines),
                    items: items)
    }

    /// Lowercase, without accents, so "BELØP" and "beløp" (and "Belop", as it is sometimes read) are the same.
    static func plain(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "æ", with: "ae")
            .folding(options: .diacriticInsensitive, locale: nil)
    }

    /// Whether `phrase` is in `text` as whole words. Both must be `plain`.
    static func contains(_ phrase: String, in text: String) -> Bool {
        text.range(of: "(?<![a-z0-9])\(NSRegularExpression.escapedPattern(for: phrase))(?![a-z0-9])",
                   options: .regularExpression) != nil
    }

    private static func containsAny(_ phrases: [String], in text: String) -> Bool {
        phrases.contains { contains($0, in: text) }
    }

    private static func matches(_ regex: NSRegularExpression, in text: String) -> [NSTextCheckingResult] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func group(_ index: Int, of match: NSTextCheckingResult, in text: String) -> String? {
        Range(match.range(at: index), in: text).map { String(text[$0]) }
    }

    // MARK: Total

    /// "1 234,50", "1.234,50", "234.50"; not a percentage, a date or a negative amount.
    private static let amountRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,\-−])(\d{1,3}(?:[ \u00A0.,']\d{3})+|\d+)[.,] ?(\d{2})(?![.,]?\d)(?!\s?%)"#)
    /// A whole amount at the end of a line: "450", "450,-", "450 kr".
    private static let wholeAmountRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,\-−])(\d{1,3}(?:[ \u00A0.]\d{3})+|\d+)(?:[.,]?[-−–]+)?\s*(?:kr\.?|nok)?\s*$"#,
        options: .caseInsensitive)

    private static let payWords = ["a betale", "til betaling", "att betala", "at betale", "amount due", "total due",
                                   "balance due", "grand total"]
    private static let totalWords = ["total", "totalt", "totalsum", "totalbelop", "sum", "summa", "i alt"]
    private static let paidWords = ["bankaxept", "visa", "mastercard", "vipps", "kort", "card", "belop", "amount",
                                    "betalt", "paid", "varekjop", "debet"]
    private static let taxWords = ["mva", "moms", "vat", "tax", "avgift", "grunnlag", "netto"]
    private static let includingWords = ["inkl", "incl", "including", "ink", "inklusive"]
    /// Lines that look like totals but are not what was paid.
    private static let otherWords = ["subtotal", "sub total", "delsum", "rabatt", "rabatter", "discount", "spart", "saved",
                                     "bonus", "trumf", "tilbake", "change", "veksel", "vekslepenger", "saldo", "antall",
                                     "items", "mottatt", "kontant", "cash", "eks", "ekskl", "excl"]

    /// "Totalt spart 45,00", "Totalt 45,00 spart", "Medlemsfordeler": what you saved, not what you paid.
    private static func isAboutSaving(_ text: String) -> Bool {
        let text = withoutAfterDiscount(text)
        return isSaved(text) || ["rabatt", "fordel", "discount"].contains(where: text.contains)
    }

    private static func isSaved(_ text: String) -> Bool {
        containsAny(["spart", "sparer", "saved", "saving", "savings"], in: text) || text.contains("besparelse")
    }

    /// "Sum etter rabatt" is still the total: only "Sum" is left of it.
    private static func withoutAfterDiscount(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<![a-z])(?:etter|after|inkl\.?|inkludert|inklusive|incl\.?|including) [a-z]*(?:rabatt|fordel|discount|saving)[a-z]*"#,
                                  with: "", options: .regularExpression)
    }

    /// Every place with an amount after a word like "Sum" is a suggestion; the best word wins, and
    /// an amount that is repeated (total, card payment, VAT table) is more likely to be right.
    /// The surest sign is that the items add up to it (`itemsSum`), less a discount for the whole purchase.
    static func total(in lines: [String], itemsSum: Int? = nil) -> Int? {
        let amounts = lines.map(amounts(in:))
        var seen: [Int: Int] = [:]
        for value in amounts.joined() { seen[value, default: 0] += 1 }

        var scores: [Int: Int] = [:]
        var paid: Set<Int> = []
        var hasItemsSum = false
        for (index, line) in lines.enumerated() {
            let label = withoutAfterDiscount(plain(textBeforeAmount(in: line)))
            // The word can be after the amount, or be a heading on the line above.
            if isAboutSaving(plain(line)) { continue }
            let isUnderSaving = index > 0 && !lines[index - 1].contains(where: \.isNumber) && isAboutSaving(plain(lines[index - 1]))
            var score: Int
            if containsAny(payWords, in: label) { score = 100 }
            else if containsAny(totalWords, in: label) { score = 80 }
            else if containsAny(paidWords, in: label) { score = 50 }
            else { continue }
            if containsAny(otherWords, in: label) { continue }
            if containsAny(taxWords, in: label) && !containsAny(includingWords, in: label) { continue }

            // A VAT table's sum line has several amounts; the one with everything in it is the largest.
            var value = amounts[index].max()
            if value == nil && score >= 80 { value = wholeAmount(in: line) }
            if value == nil && score >= 80, index + 1 < lines.count, !line.contains(where: \.isNumber),
               isOnlyAmount(lines[index + 1]) {
                value = amounts[index + 1].max() ?? wholeAmount(in: lines[index + 1])
            }
            guard let value, value > 0 else { continue }
            let repeated = min((seen[value] ?? 1) - 1, 4) * 5
            if score != 80 { paid.insert(value) }
            if value == itemsSum { hasItemsSum = true }
            if isUnderSaving { score -= 70 }
            scores[value] = max(scores[value] ?? 0, score + repeated)
        }
        if let itemsSum, hasItemsSum {
            if let discounted = scores.keys.filter({ $0 < itemsSum && $0 * 2 >= itemsSum && seen[itemsSum - $0] != nil }).max() {
                scores[discounted] = 200
            } else if paid.isEmpty || paid.contains(itemsSum) {
                scores[itemsSum] = 200
            }
        }
        return scores.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }

    static func amounts(in line: String) -> [Int] {
        matches(amountRegex, in: line).compactMap { match in
            guard let whole = group(1, of: match, in: line), let cents = group(2, of: match, in: line) else { return nil }
            return minorUnits(whole: whole, cents: cents)
        }
    }

    private static func wholeAmount(in line: String) -> Int? {
        matches(wholeAmountRegex, in: line).last
            .flatMap { group(1, of: $0, in: line) }
            .flatMap { minorUnits(whole: $0, cents: "00") }
    }

    private static func minorUnits(whole: String, cents: String) -> Int? {
        let digits = whole.filter(\.isASCIIDigit)
        guard digits.count <= 8 else { return nil }   // a long number is a reference, not a price
        return Int(digits + cents)
    }

    /// The part of a line that says what its amount is.
    private static func textBeforeAmount(in line: String) -> String {
        guard let first = matches(amountRegex, in: line).first, let range = Range(first.range, in: line) else { return line }
        return String(line[..<range.lowerBound])
    }

    /// "NOK 345,50" or "345,50": an amount standing alone ("kr" is sometimes read as "ki").
    private static func isOnlyAmount(_ line: String) -> Bool {
        line.filter(\.isLetter).count <= 3 && line.contains(where: \.isNumber)
    }

    // MARK: Items

    /// A line ending in a price: "MELK 1L  15%  22,90", "RABATT  -10,00", "BANAN  20,22 A".
    /// Groups: what is before it, a minus before, whole kroner, øre, a minus after.
    private static let priceLineRegex = try! NSRegularExpression(
        pattern: #"^(.*?)(?<![\d.,])([-−–] ?)?(\d{1,3}(?:[ \u00A0.']\d{3})+|\d+)[.,] ?(\d{2})( ?[-−–])?\s*(?:kr\.?|nok|[a-e*]|\d{1,2}(?:[.,]\d)? ?%)?\s*$"#,
        options: .caseInsensitive)
    /// "2 x 19,90" or "2 stk à 19,90", with only the price for one.
    private static let countRegex = try! NSRegularExpression(
        pattern: #"^\s*(\d{1,3})\s*(?:stk\.?)?\s*(?:x|\*|a|@)\s*$"#)

    /// Lines with an amount that is neither something bought nor taken off the price.
    private static let notItemWords = ["subtotal", "sub total", "delsum", "spart", "sparte", "saved", "bonus", "trumf",
                                       "avrunding", "oreavrunding", "saldo", "mva", "moms", "vat", "tax", "grunnlag",
                                       "dato", "date", "kl", "tlf", "telefon"]

    /// Every line with a price above the total. A name can also be on the line before its price
    /// ("BANAN" and then "0,812 kg x 24,90  20,22").
    static func items(in lines: [String]) -> [ReceiptItem] {
        var items: [ReceiptItem] = []
        /// The line just above, when it has words but no price.
        var nameAbove: String?
        for (index, line) in lines.enumerated() {
            let above = nameAbove
            nameAbove = nil
            let text = plain(line)
            if !items.isEmpty, isTotalLine(index, in: lines) { break }
            if isSaved(text) { continue }
            if containsAny(notItemWords, in: text) || !dates(in: text).isEmpty { continue }
            guard let price = linePrice(line) else {
                if let name = itemName(line), !containsAny(headingWords, in: text) { nameAbove = name }
                continue
            }

            // "Sum før rabatt", "Sum rabatter": adds up what is already on the lines above.
            if price.amount > 0, isAboutSaving(text), containsAny(payWords + totalWords, in: text) { continue }

            let isDeposit = contains("pant", in: text)
            // "Medlemsrabatt 10,00" is taken off, also when it is printed without a minus.
            if (price.amount < 0 && !isDeposit) || text.contains("rabatt") || contains("discount", in: text) {
                // Taken off the item above it. More than half of that must be for the whole purchase: a line of its own.
                let off = abs(price.amount)
                if let last = items.last, last.amountMinor >= off * 2 {
                    items[items.count - 1].amountMinor -= off
                } else {
                    items.append(ReceiptItem(name: itemName(price.label) ?? "Discount", amountMinor: -off))
                }
            } else if isDeposit, price.amount > 0, !items.isEmpty {
                items[items.count - 1].amountMinor += price.amount
            } else if let name = itemName(price.label) {
                items.append(ReceiptItem(name: name, amountMinor: price.amount))
            } else if let above {
                // Without a name above, "2 x 19,90" only explains the item before it.
                let count = matches(countRegex, in: plain(price.label)).first
                    .flatMap { group(1, of: $0, in: plain(price.label)) }.flatMap { Int($0) } ?? 1
                items.append(ReceiptItem(name: above, amountMinor: price.amount * count))
            }
        }
        return items.filter { $0.amountMinor != 0 }
    }

    private static func isTotalLine(_ index: Int, in lines: [String]) -> Bool {
        let line = lines[index]
        let label = withoutAfterDiscount(plain(textBeforeAmount(in: line)))
        guard !isAboutSaving(plain(line)), containsAny(payWords + totalWords + ["bankaxept", "visa", "mastercard", "vipps", "betalt"], in: label),
              !containsAny(otherWords.filter { $0 != "antall" && $0 != "items" }, in: label) else { return false }
        return !amounts(in: line).isEmpty || wholeAmount(in: line) != nil
            || (index + 1 < lines.count && isOnlyAmount(lines[index + 1]))
    }

    private static func linePrice(_ line: String) -> (label: String, amount: Int)? {
        guard let match = matches(priceLineRegex, in: line).first,
              let whole = group(3, of: match, in: line), let cents = group(4, of: match, in: line),
              let amount = minorUnits(whole: whole, cents: cents) else { return nil }
        let isNegative = group(2, of: match, in: line) != nil || group(5, of: match, in: line) != nil
        return (group(1, of: match, in: line) ?? "", isNegative ? -amount : amount)
    }

    /// What is printed before the price, without codes, VAT rates and counts. nil when no words are left ("2 stk x").
    private static func itemName(_ label: String) -> String? {
        // "0,812 kg x 24,90 kr/kg", also when "kr" is misread: how much of it, not what it is.
        if label.range(of: #"^\s*\d{1,3}(?:[.,]\d{1,3})?\s*(?:stk\.?|kg|x|\*|à)\s*(?:x|\*|à|a)?\s*\d+[.,]\d{2}(?!\d)"#,
                       options: [.regularExpression, .caseInsensitive]) != nil { return nil }
        var name = label
        for pattern in [#"^\s*\d{5,}\s*"#,                                                    // product code
                        #"^\s*\d{1,3}\s{2,}"#,                                               // count in a column of its own
                        #"(?:\s+|(?<=[a-z]))(?:25|15|12|0)(?:[.,]0{1,2})? ?%\s*$"#,         // VAT rate (but "MELK 1,0%" is fat)
                        #"\s+\d{1,3}(?:[.,]\d{1,3})?\s*(?:stk\.?|kg|x|\*|à)\s.*\d\s*$"#,    // "2 x 19,90"
                        #"\s{2,}[\d.,\s]+$"#] {                                              // count and price for one
            name = name.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        name = name.replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,:;*+-−–_=|\t"))
        let words = plain(name).replacingOccurrences(of: #"(?<![a-z])(?:x|stk|kg|kr|nok|a|pr)(?![a-z])"#, with: "",
                                                     options: .regularExpression)
        return words.filter(\.isLetter).count >= 2 ? name : nil
    }

    // MARK: Currency

    static func foreignCurrency(in lines: [String]) -> String? {
        let text = plain(lines.joined(separator: "\n"))
        if contains("nok", in: text) { return nil }
        let known: [(code: String, signs: [String])] = [("EUR", ["€"]), ("USD", ["$"]), ("GBP", ["£"]), ("SEK", []), ("DKK", [])]
        let found = known.filter { currency in
            text.range(of: "(?<![a-z])\(currency.code.lowercased())(?![a-z])", options: .regularExpression) != nil
                || currency.signs.contains(where: text.contains)
        }
        // SEK and DKK are also written "kr"; for the others that means the receipt is Norwegian after all.
        guard let currency = found.first else { return nil }
        if !["SEK", "DKK"].contains(currency.code), contains("kr", in: text) { return nil }
        return currency.code
    }

    // MARK: Date

    private static let yearFirstRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(20\d{2})[-./](\d{1,2})[-./](\d{1,2})(?!\d)"#)
    private static let dayFirstRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.,])(\d{1,2})[-./] ?(\d{1,2})[-./] ?(20\d{2}|\d{2})(?![\d])"#)
    private static let namedMonthRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,2})(?:\.|st|nd|rd|th)? ?([a-z]{3,9})\.?,? ?(20\d{2})(?!\d)"#)
    private static let monthFirstRegex = try! NSRegularExpression(
        pattern: #"(?<![a-z])([a-z]{3,9})\.? (\d{1,2})(?:st|nd|rd|th)?,? (20\d{2})(?!\d)"#)
    private static let timeRegex = try! NSRegularExpression(pattern: #"(?<!\d)([01]?\d|2[0-3]):[0-5]\d"#)

    /// The first three letters of each month, in Norwegian and English.
    private static let months: [String: Int] = [
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "mai": 5, "may": 5, "jun": 6, "jul": 7, "aug": 8,
        "sep": 9, "okt": 10, "oct": 10, "nov": 11, "des": 12, "dec": 12
    ]
    /// Dates on these lines are not the day of the purchase.
    private static let otherDateWords = ["forfall", "forfallsdato", "forfaller", "due", "utlop", "utloper", "expires", "expiry",
                                         "gyldig", "valid", "bytte", "byttefrist", "retur", "return", "best for", "levering"]

    static func date(in lines: [String], now: Date) -> Date? {
        let calendar = Calendar.current
        let latest = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let earliest = calendar.date(byAdding: .year, value: -10, to: now) ?? .distantPast

        var best: (date: Date, score: Int)?
        for line in lines.map(plain) where !containsAny(otherDateWords, in: line) {
            var score = 0
            if containsAny(["dato", "date", "kjopsdato", "fakturadato"], in: line) { score += 2 }
            if !matches(timeRegex, in: line).isEmpty { score += 2 }
            for parts in dates(in: line) {
                guard let date = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)),
                      // 31.02 would become 3 March.
                      calendar.component(.day, from: date) == parts.day, calendar.component(.month, from: date) == parts.month,
                      date >= earliest, date < latest else { continue }
                if score > (best?.score ?? -1) { best = (date, score) }
            }
        }
        return best?.date
    }

    private static func dates(in line: String) -> [(year: Int, month: Int, day: Int)] {
        func numbers(_ match: NSTextCheckingResult) -> [Int] {
            (1...3).compactMap { group($0, of: match, in: line).flatMap { Int($0) } }
        }
        var found: [(year: Int, month: Int, day: Int)] = []
        for match in matches(yearFirstRegex, in: line) {
            let n = numbers(match)
            if n.count == 3 { found.append((n[0], n[1], n[2])) }
        }
        for match in matches(dayFirstRegex, in: line) {
            let n = numbers(match)
            guard n.count == 3 else { continue }
            let year = n[2] < 100 ? 2000 + n[2] : n[2]
            // American receipts have the month first; it shows when the "month" is more than 12.
            found.append(n[1] > 12 ? (year, n[0], n[1]) : (year, n[1], n[0]))
        }
        for match in matches(namedMonthRegex, in: line) {
            if let day = group(1, of: match, in: line).flatMap({ Int($0) }),
               let month = group(2, of: match, in: line).flatMap({ months[String($0.prefix(3))] }),
               let year = group(3, of: match, in: line).flatMap({ Int($0) }) {
                found.append((year, month, day))
            }
        }
        for match in matches(monthFirstRegex, in: line) {
            if let month = group(1, of: match, in: line).flatMap({ months[String($0.prefix(3))] }),
               let day = group(2, of: match, in: line).flatMap({ Int($0) }),
               let year = group(3, of: match, in: line).flatMap({ Int($0) }) {
                found.append((year, month, day))
            }
        }
        return found
    }

    // MARK: Shop

    /// Words on the first lines that are not the shop's name.
    private static let headingWords = ["kvittering", "salgskvittering", "receipt", "faktura", "invoice", "velkommen", "welcome",
                                       "org", "orgnr", "organisasjonsnummer", "foretaksregisteret", "tlf", "telefon", "phone",
                                       "tel", "dato", "date", "kopi", "copy", "kasse", "bong", "ordre", "order", "takk", "www"]

    /// The shop's name is at the top: a known chain in the first lines, or else the first line that looks like a name.
    static func merchant(in lines: [String]) -> String? {
        let top = lines.prefix(8)
        // Not on lines with a price: "Dagens meny 189,00" is lunch, not the shop Meny.
        for line in top where amounts(in: line).isEmpty {
            if let shop = ReceiptShop.known(in: plain(line)) { return shop.name }
        }
        guard let line = top.first(where: looksLikeName) else { return nil }
        return tidyName(line)
    }

    private static func looksLikeName(_ line: String) -> Bool {
        let text = plain(line)
        let letters = text.filter(\.isLetter).count
        return letters >= 3
            && letters > text.filter(\.isNumber).count
            && amounts(in: line).isEmpty
            && !containsAny(headingWords, in: text)
            && !text.contains("@") && !text.contains(".no") && !text.contains(".com")
            && text.range(of: #"(?<!\d)\d{4} [a-z]"#, options: .regularExpression) == nil   // "0150 Oslo"
    }

    /// "KAFFEBAREN OSLO AS" → "Kaffebaren Oslo".
    private static func tidyName(_ line: String) -> String {
        var name = line.replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if let company = name.range(of: #"\s+(AS|ASA|A/S)$"#, options: .regularExpression) {
            name.removeSubrange(company)
        }
        return name == name.uppercased() ? name.capitalized : name
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
