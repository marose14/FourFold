import Foundation
import PDFKit
import Vision

/// Reads the text on a receipt: the text itself from a PDF that has it, or else with Apple's text recognition.
/// It runs on the phone; nothing is sent anywhere.
enum ReceiptReader {
    static func read(_ capture: ReceiptCapture, now: Date = .now) async -> ReceiptInfo {
        await Task.detached(priority: .userInitiated) {
            // The text in a PDF has no misread letters. But a scanned PDF can have none, or badly read text:
            // when it doesn't add up, the picture may do better.
            let text = ReceiptParser.parse(lines: capture.text.flatMap { rows(withoutWatermark($0)) }, now: now)
            if text.addsUp { return text }
            let picture = ReceiptParser.parse(lines: capture.pages.flatMap(lines(in:)), now: now)
            let isTextUsable = text.totalMinor != nil && !text.items.isEmpty
            return isTextUsable && !picture.addsUp ? text : picture
        }.value
    }

    /// The text on a PDF page. A line is divided where there is a wide gap, as between a name and its price.
    static func words(on page: PDFPage) -> [Word] {
        let box = page.bounds(for: .cropBox)
        guard box.width > 0, box.height > 0, let all = page.selection(for: box) else { return [] }
        let text = (page.string ?? "") as NSString
        return all.selectionsByLine().flatMap { line -> [Word] in
            let bounds = line.bounds(for: page)
            var pieces: [(text: String, left: CGFloat, right: CGFloat)] = []
            for part in 0..<line.numberOfTextRanges(on: page) {
                let range = line.range(at: part, on: page)
                var hasSpace = false
                for index in range.location..<min(NSMaxRange(range), text.length) {
                    // "Ä" can be stored as two characters, an A and its dots: that is one letter.
                    let whole = text.rangeOfComposedCharacterSequence(at: index)
                    guard whole.location == index else { continue }
                    let letter = text.substring(with: whole)
                    if letter.allSatisfy(\.isWhitespace) {
                        hasSpace = true
                        continue
                    }
                    // Not `characterBounds(at:)`: it doesn't count line breaks, so it gives the place of another letter.
                    guard let place = page.selection(for: NSRange(location: index, length: 1))?.bounds(for: page) else { continue }
                    if let last = pieces.last, place.minX >= last.left, place.minX - last.right < bounds.height {
                        pieces[pieces.count - 1].text += (hasSpace ? " " : "") + letter
                        pieces[pieces.count - 1].right = max(last.right, place.maxX)
                    } else {
                        pieces.append((letter, place.minX, place.maxX))
                    }
                    hasSpace = false
                }
            }
            let top = (bounds.maxY - box.minY) / box.height
            return pieces.map {
                Word(text: $0.text, left: CGPoint(x: ($0.left - box.minX) / box.width, y: top),
                     right: CGPoint(x: ($0.right - box.minX) / box.width, y: top),
                     height: bounds.height / box.height, middle: (bounds.midY - box.minY) / box.height)
            }
        }
    }

    /// Leaves out large text printed across the lines, such as "KVITTERING" on receipts from Coop.
    /// A shop's name can be as large, but has no other text beside it.
    static func withoutWatermark(_ words: [Word]) -> [Word] {
        let heights = words.map(\.height).sorted()
        guard let usual = heights.dropFirst(heights.count / 2).first else { return words }
        return words.filter { word in
            // Prices and totals can be large too.
            guard word.height > usual * 1.5, !word.text.contains(where: \.isNumber) else { return true }
            let lines = words.filter { $0.height < usual * 1.5 && abs($0.middle - word.middle) < word.height / 2 }.map(\.middle)
            let isAcrossLines = (lines.max() ?? 0) - (lines.min() ?? 0) > usual * 0.7
            // Or a letter or two of it.
            return !isAcrossLines && !(word.text.count <= 2 && !lines.isEmpty)
        }
    }

    /// The text on a page, one string per printed line, top to bottom.
    static func lines(in page: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Correcting to real words does more harm than good on shop names and shortened product names.
        request.usesLanguageCorrection = false
        // Older iOS versions know fewer languages.
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let wanted = ["nb-NO", "no-NO", "en-US"].filter(supported.contains)
        if !wanted.isEmpty { request.recognitionLanguages = wanted }
        try? VNImageRequestHandler(cgImage: page).perform([request])
        return rows(withoutWatermark((request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first.map {
                Word(text: $0.string, left: observation.topLeft, right: observation.topRight,
                     height: observation.boundingBox.height, middle: observation.boundingBox.midY)
            }
        }))
    }

    /// A piece of text and where it is on the page (0…1, from the bottom left).
    struct Word {
        let text: String
        /// Top left and top right corners.
        let left: CGPoint
        let right: CGPoint
        let height: CGFloat
        let middle: CGFloat
    }

    /// Puts pieces that are on the same printed line together: a name on the left and its price far to the right
    /// are recognised separately. A slightly crooked photo is straightened first.
    static func rows(_ words: [Word]) -> [String] {
        let slopes = words.filter { $0.right.x - $0.left.x > 0.15 }
            .map { ($0.right.y - $0.left.y) / ($0.right.x - $0.left.x) }.sorted()
        let slope = slopes.isEmpty ? 0 : slopes[slopes.count / 2]
        func level(_ word: Word) -> CGFloat { word.middle - slope * (word.left.x + word.right.x) / 2 }

        var rows: [[Word]] = []
        for word in words.sorted(by: { level($0) > level($1) }) {
            if let first = rows.last?.first,
               abs(level(first) - level(word)) < min(first.height, word.height) * 0.5 {
                rows[rows.count - 1].append(word)
            } else {
                rows.append([word])
            }
        }
        // Two spaces between the pieces, so "2" and "345,50" in different columns aren't read as 2 345,50.
        return rows.map { $0.sorted { $0.left.x < $1.left.x }.map(\.text).joined(separator: "  ") }
    }
}
