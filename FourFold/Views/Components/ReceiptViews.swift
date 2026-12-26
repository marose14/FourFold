import PhotosUI
import QuickLook
import SwiftUI
import VisionKit

// Adding a receipt (camera, photos or files), and showing the one that was added.

// MARK: - Add a receipt

/// The ways to add a receipt.
enum ReceiptWay {
    case camera, photos, files
}

/// A button that asks how to add a receipt: take a picture, choose a photo or choose a file.
struct ReceiptPicker<Label: View>: View {
    var onPick: (ReceiptSource) -> Void
    @ViewBuilder var label: () -> Label

    @State private var way: ReceiptWay?

    var body: some View {
        Menu {
            ReceiptWayButtons(way: $way)
        } label: {
            label()
        }
        .menuOrder(.fixed)   // the camera first, also when the menu opens upwards
        .addsReceipt($way, onPick: onPick)
    }
}

/// The choices themselves, for a menu that also has other things in it. The menu needs `addsReceipt`.
struct ReceiptWayButtons: View {
    @Binding var way: ReceiptWay?

    var body: some View {
        if VNDocumentCameraViewController.isSupported {
            Button("Take picture", systemImage: "camera") { way = .camera }
        }
        Button("Choose photo", systemImage: "photo.on.rectangle") { way = .photos }
        Button("Choose file", systemImage: "folder") { way = .files }
    }
}

extension View {
    /// Opens the camera, the photos or the files when `way` is set, and passes on what was picked.
    func addsReceipt(_ way: Binding<ReceiptWay?>, onPick: @escaping (ReceiptSource) -> Void) -> some View {
        modifier(AddsReceipt(way: way, onPick: onPick))
    }
}

private struct AddsReceipt: ViewModifier {
    @Binding var way: ReceiptWay?
    var onPick: (ReceiptSource) -> Void

    @State private var photo: PhotosPickerItem?
    @State private var cameraFailed = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: isOpen(.camera)) {
                ReceiptCamera { result in
                    way = nil
                    switch result {
                    case .success(let pictures): if !pictures.isEmpty { onPick(.pictures(pictures)) }
                    case .failure: cameraFailed = true
                    }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: isOpen(.photos), selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                onPick(.photo(item))
            }
            .fileImporter(isPresented: isOpen(.files), allowedContentTypes: [.image, .pdf]) { result in
                if case .success(let url) = result { onPick(.file(url)) }
            }
            .alert(L("The camera can't be used"), isPresented: $cameraFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(L("Allow FourFold to use the camera in Settings → Privacy & Security → Camera."))
            }
    }

    private func isOpen(_ this: ReceiptWay) -> Binding<Bool> {
        Binding(get: { way == this }, set: { if !$0, way == this { way = nil } })
    }
}

/// Apple's document camera: finds the edges of the receipt, crops and straightens it.
/// A long receipt can be photographed in several parts.
private struct ReceiptCamera: UIViewControllerRepresentable {
    /// The pictures taken, or none when cancelled.
    var onFinish: (Result<[Data], Error>) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: (Result<[Data], Error>) -> Void

        init(onFinish: @escaping (Result<[Data], Error>) -> Void) {
            self.onFinish = onFinish
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish(.success((0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.9) }))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish(.success([]))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish(.failure(error))
        }
    }
}

extension View {
    /// Covers the screen with "Reading receipt…" while `scanner` works, and shows its messages.
    func receiptReading(_ scanner: ReceiptScanner) -> some View {
        modifier(ReceiptReading(scanner: scanner))
    }
}

private struct ReceiptReading: ViewModifier {
    @Bindable var scanner: ReceiptScanner

    func body(content: Content) -> some View {
        content
            .overlay {
                if scanner.isReading {
                    ZStack {
                        Theme.ink.opacity(0.25).ignoresSafeArea()
                        Card {
                            VStack(spacing: Spacing.m) {
                                ProgressView()
                                Text("Reading receipt…")
                                    .font(AppFont.body)
                                    .foregroundStyle(Theme.ink)
                                Button("Fill in myself") { scanner.skip() }
                                    .font(AppFont.body)
                                    .tint(Theme.slate)
                            }
                            .padding(Spacing.m)
                        }
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: scanner.isReading)
            .alert(L("Receipt"), isPresented: Binding(get: { scanner.message != nil },
                                                   set: { if !$0 { scanner.message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(scanner.message ?? "")
            }
    }
}

// MARK: - Show a receipt

/// The receipt that was added: a small picture, tap to open it, × to remove it.
struct ReceiptCard: View {
    let id: UUID
    /// Reads the file; only called for the small picture and when the receipt is opened.
    let load: () -> ReceiptFile?
    var onRemove: () -> Void

    @State private var picture: CGImage?
    /// The copy being shown; removed again when it is closed.
    @State private var openedURL: URL?

    var body: some View {
        HStack(spacing: Spacing.s) {
            Button(action: open) {
                HStack(spacing: Spacing.s) {
                    thumbnail
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Receipt")
                            .font(AppFont.body)
                        Text("Tap to open")
                            .font(AppFont.caption)
                            .foregroundStyle(Theme.ink.opacity(0.6))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .combine)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(AppFont.icon(20, weight: .regular))
                    .foregroundStyle(Theme.ink.opacity(0.4))
                    .frame(width: Size.tapTarget, height: Size.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Remove receipt")
        }
        .foregroundStyle(Theme.ink)
        .task(id: id) {
            guard let file = load() else { return }
            picture = await Task.detached { file.thumbnail(maxPixels: 300) }.value
        }
        .fullScreenCover(isPresented: Binding(get: { openedURL != nil }, set: { if !$0 { close() } })) {
            if let openedURL {
                ReceiptViewer(url: openedURL, onClose: close)
                    .ignoresSafeArea()
            }
        }
    }

    private func close() {
        if let openedURL { try? FileManager.default.removeItem(at: openedURL) }
        openedURL = nil
    }

    private var thumbnail: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Theme.beige.opacity(0.5))
            .frame(width: 44, height: 56)
            .overlay {
                if let picture {
                    Image(decorative: picture, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "doc.text")
                        .foregroundStyle(Theme.slate)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func open() {
        guard let file = load() else { return }
        let url = FileManager.default.temporaryDirectory.appending(path: "Receipt.\(file.kind.fileExtension)")
        do {
            try file.data.write(to: url, options: [.atomic, .completeFileProtection])
            openedURL = url
        } catch {
            openedURL = nil
        }
    }
}

/// Apple's file viewer (zoom, search in PDFs, share). SwiftUI's own `quickLookPreview` also offers to
/// draw on the file, which would be lost: this is only a copy.
private struct ReceiptViewer: UIViewControllerRepresentable {
    let url: URL
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let viewer = QLPreviewController()
        viewer.dataSource = context.coordinator
        viewer.delegate = context.coordinator
        viewer.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { _ in onClose() })
        return UINavigationController(rootViewController: viewer)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    final class Coordinator: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
        let url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }

        func previewController(_ controller: QLPreviewController, editingModeFor previewItem: QLPreviewItem) -> QLPreviewItemEditingMode {
            .disabled
        }
    }
}
