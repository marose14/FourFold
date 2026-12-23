import Foundation
import Vision

/// Reads the text on a receipt with Apple's text recognition. It runs on the phone; nothing is sent anywhere.
enum ReceiptReader {
    static func read(_ pages: [CGImage], now: Date = .now) async -> ReceiptInfo {
        await Task.detached(priority: .userInitiated) {
            ReceiptParser.parse(lines: pages.flatMap(lines(in:)), now: now)
        }.value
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
        return rows((request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first.map {
                Word(text: $0.string, left: observation.topLeft, right: observation.topRight,
                     height: observation.boundingBox.height, middle: observation.boundingBox.midY)
            }
        })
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
