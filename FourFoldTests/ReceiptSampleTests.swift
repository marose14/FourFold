import Foundation
import Testing

/// Real receipts in the folder "Receipt samples", with what should be read from each in its `Answers.txt`.
/// They are private and not in git: without the folder these tests are skipped.
/// To add one, put the file there and its answer in the list.
private struct ReceiptSample: CustomTestStringConvertible {
    let file: String
    let shop: String
    let date: String
    let total: String
    /// "name = price"
    let items: [String]

    var testDescription: String { file }

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Receipt samples")

    static let all: [ReceiptSample] = {
        guard let text = try? String(contentsOf: folder.appendingPathComponent("Answers.txt"), encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n# ").dropFirst().map { part in
            var lines = part.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let file = lines.removeFirst()
            func take(_ label: String) -> String {
                guard let index = lines.firstIndex(where: { $0.hasPrefix(label) }) else { return "not shown" }
                return String(lines.remove(at: index).dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
            }
            return ReceiptSample(file: file, shop: take("Shop:"), date: take("Date:"), total: take("Total:"), items: lines)
        }
    }()
}

/// One at a time: text recognition gets stuck when many pictures are read at once.
@Suite("Reading your own receipts", .serialized, .enabled(if: !ReceiptSample.all.isEmpty))
struct ReceiptSampleTests {
    private func kroner(_ amount: Int?) -> String {
        guard let amount else { return "not shown" }
        return (amount < 0 ? "-" : "") + "\(abs(amount) / 100)," + String(format: "%02d", abs(amount) % 100)
    }

    /// A full stop at the end of a name doesn't matter.
    private func tidy(_ item: String) -> String { item.replacingOccurrences(of: ". = ", with: " = ") }

    /// The same price, and at most one letter of the name misread, added or left out: it happens in pictures.
    /// "ø" may be read as "o": iOS 17 doesn't know Norwegian.
    private func isAlmost(_ a: String, _ b: String) -> Bool {
        guard let nameA = a.range(of: " = "), let nameB = b.range(of: " = "),
              a[nameA.lowerBound...] == b[nameB.lowerBound...] else { return false }
        let changes = Array(ReceiptParser.plain(String(a[..<nameA.lowerBound])))
            .difference(from: Array(ReceiptParser.plain(String(b[..<nameB.lowerBound]))))
        return changes.insertions.count <= 1 && changes.removals.count <= 1
    }

    @Test("Everything on it is read", .timeLimit(.minutes(2)), arguments: ReceiptSample.all)
    fileprivate func sample(_ sample: ReceiptSample) async throws {
        let capture = try ReceiptCapture(fileData: Data(contentsOf: ReceiptSample.folder.appendingPathComponent(sample.file)))
        let info = await ReceiptReader.read(capture)
        let date = info.date.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }
        #expect((info.merchant ?? "not shown") == sample.shop)
        #expect((date.map { String(format: "%02d.%02d.%d", $0.day!, $0.month!, $0.year!) } ?? "not shown") == sample.date)
        #expect(kroner(info.totalMinor) == sample.total)
        let found = info.items.map { tidy("\($0.name) = \(kroner($0.amountMinor))") }
        let expected = sample.items.map(tidy)
        let missing = expected.filter { !found.contains($0) }, extra = found.filter { !expected.contains($0) }
        let isRight = found.count == expected.count && zip(found, expected).allSatisfy { a, b in
            a == b || (sample.file.hasSuffix(".pdf") ? false : isAlmost(a, b))
        }
        #expect(isRight, "missing: \(missing), instead: \(extra)")
    }
}
