import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// "FourFold" in the share menu of other apps. Hands the picture or PDF over to the app and opens it,
/// where the receipt is read like a scanned one (see `SharedReceipts`).
final class ShareViewController: UIViewController {
    private let label = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let button = UIButton(configuration: .borderedProminent())

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light   // like the app
        view.backgroundColor = .systemBackground
        label.text = L("Opening FourFold…")
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.numberOfLines = 0
        spinner.startAnimating()
        button.configuration?.title = "OK"
        button.isHidden = true
        button.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [spinner, label, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor)
        ])
        Task { await handOver() }
    }

    private func handOver() async {
        do {
            let files = try await loadFiles()
            defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
            try SharedReceipts.add(files)
        } catch {
            show(L("This can't be used as a receipt. Share a picture or a PDF."))
            return
        }
        if await openApp() {
            finish()
        } else {
            show(L("The receipt is ready. Open FourFold to add it."))
        }
    }

    private func show(_ message: String) {
        spinner.isHidden = true
        label.text = message
        button.isHidden = false
    }

    private func finish() { extensionContext?.completeRequest(returningItems: nil) }

    /// SwiftUI's way of opening a link also works in a share extension; `extensionContext.open` does not.
    private func openApp() async -> Bool {
        await withCheckedContinuation { done in
            var isDone = false
            func finish(_ opened: Bool) {
                if !isDone { done.resume(returning: opened) }
                isDone = true
            }
            EnvironmentValues().openURL(SharedReceipts.appURL) { finish($0) }
            // In case no answer comes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { finish(false) }
        }
    }

    // MARK: What was shared

    /// The first PDF, or else every picture (the pages of one receipt).
    private func loadFiles() async throws -> [URL] {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        if let pdf = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) }) {
            return [try await copy(of: pdf, type: UTType.pdf.identifier)]
        }
        var pictures: [URL] = []
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            pictures.append(try await picture(from: provider))
        }
        guard !pictures.isEmpty else { throw CocoaError(.fileReadUnsupportedScheme) }
        return pictures
    }

    private func picture(from provider: NSItemProvider) async throws -> URL {
        for type in provider.registeredTypeIdentifiers where UTType(type)?.conforms(to: .image) == true {
            guard let file = try? await copy(of: provider, type: type) else { continue }
            if Self.isPicture(file) { return file }
            try? FileManager.default.removeItem(at: file)
        }
        // A picture that is only in the other app's memory (a `UIImage`) comes without a picture file.
        guard let data = try await image(from: provider).jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileReadCorruptFile) }
        let file = Self.temporaryFile()
        try data.write(to: file)
        return file
    }

    private static func isPicture(_ file: URL) -> Bool {
        CGImageSourceCreateWithURL(file as CFURL, nil).map { CGImageSourceGetCount($0) > 0 } ?? false
    }

    private func image(from provider: NSItemProvider) async throws -> UIImage {
        try await withCheckedThrowingContinuation { done in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier) { item, error in
                let image = item as? UIImage ?? (item as? Data).flatMap(UIImage.init) ?? (item as? URL).flatMap { UIImage(contentsOfFile: $0.path) }
                if let image { done.resume(returning: image) } else { done.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
            }
        }
    }

    private func copy(of provider: NSItemProvider, type: String) async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                // The file is gone once this returns.
                done.resume(with: Result {
                    guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                    let file = Self.temporaryFile()
                    try FileManager.default.copyItem(at: url, to: file)
                    return file
                })
            }
        }
    }

    private nonisolated static func temporaryFile() -> URL { .temporaryDirectory.appending(path: UUID().uuidString) }
}
