import PhotosUI
import SwiftData
import SwiftUI

/// Where a receipt comes from.
enum ReceiptSource {
    /// Photographed pages (JPEG).
    case pictures([Data])
    case photo(PhotosPickerItem)
    case file(URL)
    /// From the share menu of another app: a PDF, or a picture of each page.
    case shared([Data])
}

/// What to do with the items on a receipt.
enum ReceiptItemSorting {
    case ignore
    /// Find a category for each.
    case sort
    /// List them, all in the category that was already chosen.
    case keepTogether(in: MoneyCategory)
}

/// Loads a receipt and reads it, while the screen shows "Reading receipt…" (see `receiptReading`).
@MainActor
@Observable
final class ReceiptScanner {
    private(set) var isReading = false
    /// Something to tell the user, shown as an alert.
    var message: String?
    private var task: Task<Void, Never>?

    /// - Parameters:
    ///   - fillsIn: false only adds the file, when there is nothing left to fill in.
    ///   - items: whether to list the items too, to divide the purchase by.
    ///   - onAttach: called as soon as the file itself is ready to save.
    ///   - onRead: called with what was found, the category it seems to belong in and the items (if any).
    ///     Not called when skipped.
    func read(_ source: ReceiptSource, fillsIn: Bool, items sorting: ReceiptItemSorting, categories: [MoneyCategory], in context: ModelContext,
              onAttach: @escaping (ReceiptFile) -> Void,
              onRead: @escaping (ReceiptInfo, MoneyCategory?, [PlacedItem]) -> Void) {
        task?.cancel()
        isReading = true
        task = Task {
            do {
                let capture = try await Self.load(source)
                guard !Task.isCancelled else { return }
                onAttach(capture.file)
                guard fillsIn else {
                    isReading = false
                    return
                }
                let info = await ReceiptReader.read(capture.pages)
                guard !Task.isCancelled else { return }
                let category = await ReceiptCategories.suggest(for: info, among: categories, in: context)
                guard !Task.isCancelled else { return }
                let items: [PlacedItem]
                switch sorting {
                case .ignore: items = []
                case .sort: items = await ReceiptCategories.place(info, fallback: category, among: categories)
                case .keepTogether(let chosen):
                    items = await ReceiptCategories.place(info, fallback: chosen, sorts: false, among: categories)
                }
                guard !Task.isCancelled else { return }
                isReading = false
                if info.foundNothing {
                    message = L("The receipt is added, but nothing could be read from it. Fill in the rest yourself.")
                }
                onRead(info, category, items)
            } catch {
                guard !Task.isCancelled else { return }
                isReading = false
                message = error.localizedDescription
            }
        }
    }

    /// Stop reading and fill in the rest by hand. A receipt that is already loaded stays added.
    func skip() {
        task?.cancel()
        isReading = false
    }

    private static func load(_ source: ReceiptSource) async throws -> ReceiptCapture {
        switch source {
        case .pictures(let pictures):
            return try await Task.detached { try ReceiptCapture(pictures: pictures) }.value
        case .photo(let item):
            guard let data = try await item.loadTransferable(type: Data.self) else { throw ReceiptError.unreadable }
            return try await Task.detached { try ReceiptCapture(fileData: data) }.value
        case .shared(let files):
            return try await Task.detached {
                files.count == 1 ? try ReceiptCapture(fileData: files[0]) : try ReceiptCapture(pictures: files)
            }.value
        case .file(let url):
            return try await Task.detached {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                return try ReceiptCapture(fileData: Data(contentsOf: url))
            }.value
        }
    }
}
