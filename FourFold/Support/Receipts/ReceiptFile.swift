import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// The picture or PDF saved with a transaction (see `Receipt`).
struct ReceiptFile: Identifiable, Equatable {
    enum Kind: String {
        case jpeg, pdf

        var fileExtension: String { self == .pdf ? "pdf" : "jpg" }
    }

    var id = UUID()
    let data: Data
    let kind: Kind

    /// The same id is the same file (comparing the data itself would be slow).
    static func == (a: ReceiptFile, b: ReceiptFile) -> Bool { a.id == b.id }

    /// A small picture of the (first) page.
    func thumbnail(maxPixels: Int) -> CGImage? {
        switch kind {
        case .jpeg: return ReceiptImages.image(from: data, maxPixels: maxPixels)
        case .pdf: return PDFDocument(data: data)?.page(at: 0).flatMap { ReceiptImages.image(of: $0, maxPixels: maxPixels) }
        }
    }
}

enum ReceiptError: LocalizedError {
    case unreadable
    case locked
    case tooBig

    var errorDescription: String? {
        switch self {
        case .unreadable: return L("This file can't be used as a receipt. Choose a picture or a PDF.")
        case .locked: return L("This PDF is protected with a password.")
        case .tooBig: return L("This PDF is too big. The largest size is 15 MB.")
        }
    }
}

/// A receipt that was just photographed or picked: the file to save, and its pages in full detail for reading.
struct ReceiptCapture {
    let file: ReceiptFile
    let pages: [CGImage]
    /// The text on each page of a PDF that has it as text, with where it is. Empty for pictures.
    var text: [[ReceiptReader.Word]] = []
}

extension ReceiptCapture {
    /// Pictures are saved at this size: easy to read, and about half a megabyte each.
    private static let savedPixels = 2400
    private static let savedQuality = 0.6
    /// Small print on a long receipt needs more detail to be read than to be looked at.
    private static let readingPixels = 4000
    private static let maxPagesRead = 5
    private static let maxPDFBytes = 15 * 1024 * 1024

    /// A picture or PDF picked from Files or Photos.
    init(fileData: Data) throws {
        guard let pdf = PDFDocument(data: fileData) else {
            try self.init(pictures: [fileData])
            return
        }
        if pdf.isLocked { throw ReceiptError.locked }
        if fileData.count > Self.maxPDFBytes { throw ReceiptError.tooBig }
        let pages = (0..<min(pdf.pageCount, Self.maxPagesRead)).compactMap { index in
            pdf.page(at: index).flatMap { ReceiptImages.image(of: $0, maxPixels: Self.readingPixels) }
        }
        guard !pages.isEmpty else { throw ReceiptError.unreadable }
        let text = (0..<min(pdf.pageCount, Self.maxPagesRead)).compactMap { pdf.page(at: $0).map(ReceiptReader.words(on:)) }
        self.init(file: ReceiptFile(data: fileData, kind: .pdf), pages: pages, text: text)
    }

    /// One or more photographed pages. Several pages are saved together as one PDF.
    /// Saving them again also leaves out hidden details such as where a photo was taken.
    init(pictures: [Data]) throws {
        let saved = pictures.compactMap { data in
            ReceiptImages.image(from: data, maxPixels: Self.savedPixels)
                .flatMap { ReceiptImages.jpeg($0, quality: Self.savedQuality) }
        }
        guard let first = saved.first, saved.count == pictures.count else { throw ReceiptError.unreadable }
        let file: ReceiptFile
        if saved.count == 1 {
            file = ReceiptFile(data: first, kind: .jpeg)
        } else {
            guard let pdf = ReceiptImages.pdf(fromJPEGs: saved) else { throw ReceiptError.unreadable }
            file = ReceiptFile(data: pdf, kind: .pdf)
        }
        self.init(file: file, pages: pictures.prefix(Self.maxPagesRead).compactMap {
            ReceiptImages.image(from: $0, maxPixels: Self.readingPixels)
        })
    }
}

/// Scaling and converting pictures and PDF pages.
enum ReceiptImages {
    /// The picture turned the right way up and no larger than `maxPixels` on its longest side.
    static func image(from data: Data, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ] as CFDictionary)
    }

    /// A PDF page drawn on white. Small pages are enlarged, but at most four times.
    static func image(of page: PDFPage, maxPixels: Int) -> CGImage? {
        var size = page.bounds(for: .cropBox).size
        if page.rotation % 180 != 0 { size = CGSize(width: size.height, height: size.width) }
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(CGFloat(maxPixels) / max(size.width, size.height), 4)
        guard let context = CGContext(data: nil,
                                      width: max(Int(size.width * scale), 1), height: max(Int(size.height * scale), 1),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }

    static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// One PDF page per picture.
    static func pdf(fromJPEGs pictures: [Data]) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for picture in pictures {
            guard let provider = CGDataProvider(data: picture as CFData),
                  let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true,
                                      intent: .defaultIntent) else { return nil }
            // As wide as an A5 page, so it opens at a natural size.
            let width: CGFloat = 420
            var box = CGRect(x: 0, y: 0, width: width, height: width * CGFloat(image.height) / CGFloat(image.width))
            context.beginPage(mediaBox: &box)
            context.draw(image, in: box)
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }
}
