import Foundation

/// Receipts on their way from the share menu of another app to FourFold. The share extension (`ShareExtension/`) puts
/// them in a folder that both can reach. The app opens them from there, and removes each one when its page is closed.
/// This file is part of both the app and the extension.
enum SharedReceipts {
    /// Also in both `.entitlements` files.
    static let groupID = "group.com.marose.fourfold"
    /// Opens the app (the scheme is in the app's `Info.plist`).
    static let appURL = URL(string: "fourfold://receipt")!

    private static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appending(path: "Shared receipts", directoryHint: .isDirectory)
    }

    /// Leaves one receipt for the app: a PDF, or a picture of each page.
    static func add(_ files: [URL]) throws {
        guard let folder, !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        let id = UUID().uuidString
        // Hidden until everything is copied, so the app never takes half a receipt.
        let unfinished = folder.appending(path: ".\(id)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: unfinished, withIntermediateDirectories: true)
        do {
            for (index, file) in files.enumerated() {
                try FileManager.default.copyItem(at: file, to: unfinished.appending(path: String(format: "%03d", index)))
            }
            try FileManager.default.moveItem(at: unfinished, to: folder.appending(path: id, directoryHint: .isDirectory))
        } catch {
            try? FileManager.default.removeItem(at: unfinished)
            throw error
        }
    }

    /// A receipt for the app to open: its files, in order.
    struct Waiting {
        let id: String
        let files: [Data]
    }

    /// The receipt that has waited longest. It stays in the folder until `remove`.
    static func next(except opened: Set<String>) -> Waiting? {
        guard let folder, let waiting = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles) else { return nil }
        func created(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
        for receipt in waiting.filter({ !opened.contains($0.lastPathComponent) }).sorted(by: { created($0) < created($1) }) {
            let files = (try? FileManager.default.contentsOfDirectory(at: receipt, includingPropertiesForKeys: nil)) ?? []
            let pages = files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { try? Data(contentsOf: $0) }
            if !pages.isEmpty { return Waiting(id: receipt.lastPathComponent, files: pages) }
            try? FileManager.default.removeItem(at: receipt)   // nothing in it
        }
        return nil
    }

    static func remove(_ id: String) {
        guard let folder, !id.isEmpty else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: id, directoryHint: .isDirectory))
    }
}
