import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Xử lý ảnh bằng ImageIO/CoreGraphics (chạy ngoài main thread).
enum ImageOps {
    enum Failure: LocalizedError {
        case unreadable(String), unwritable
        var errorDescription: String? {
            switch self {
            case let .unreadable(name): LF("can't read “%@”", name)
            case .unwritable: L("can't write the file")
            }
        }
    }

    static func source(_ url: URL) throws -> CGImageSource {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw Failure.unreadable(url.lastPathComponent) }
        return s
    }

    static func pixelSize(_ url: URL) -> CGSize? {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let orientation = p[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    /// Ảnh đã xoay đúng chiều EXIF, cạnh dài tối đa `maxPixel` (nil = giữ nguyên cỡ).
    static func image(_ url: URL, maxPixel: Int? = nil) throws -> CGImage {
        let s = try source(url)
        let size = pixelSize(url) ?? CGSize(width: 4096, height: 4096)
        let limit = maxPixel ?? Int(max(size.width, size.height))
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(limit, 1),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(s, 0, opts as CFDictionary) else {
            throw Failure.unreadable(url.lastPathComponent)
        }
        return img
    }

    /// Loại ảnh ghi được; ảnh nguồn lạ thì ghi PNG.
    static func writableType(for url: URL) -> UTType {
        let t = UTType(filenameExtension: url.pathExtension) ?? .png
        let writable = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        return writable.contains(t.identifier) ? t : .png
    }

    static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double? = nil) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw Failure.unwritable
        }
        var props: [CFString: Any] = [:]
        if let quality { props[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Failure.unwritable }
    }

    static func resize(_ url: URL, maxPixel: Int?, scale: Double?, to dest: URL) throws {
        let size = pixelSize(url) ?? .zero
        let longEdge = max(size.width, size.height)
        let target = scale.map { Int((longEdge * $0).rounded()) } ?? maxPixel ?? Int(longEdge)
        let img = try image(url, maxPixel: max(1, min(target, Int(longEdge))))
        try write(img, to: dest, type: writableType(for: dest), quality: 0.9)
    }

    static func convert(_ url: URL, to dest: URL, type: UTType, quality: Double) throws {
        try write(try image(url), to: dest, type: type, quality: quality)
    }

    /// Bỏ EXIF/GPS/XMP. Thử chép thẳng dữ liệu ảnh (không nén lại); không được thì vẽ lại.
    static func stripMetadata(_ url: URL, to dest: URL) throws {
        let s = try source(url)
        let type = writableType(for: dest)
        if let d = CGImageDestinationCreateWithURL(dest as CFURL, type.identifier as CFString, 1, nil) {
            let opts: [CFString: Any] = [
                kCGImageDestinationMetadata: CGImageMetadataCreateMutable(),
                kCGImageDestinationMergeMetadata: false,
                kCGImageMetadataShouldExcludeXMP: true,
                kCGImageMetadataShouldExcludeGPS: true,
            ]
            var error: Unmanaged<CFError>?
            if CGImageDestinationCopyImageSource(d, s, opts as CFDictionary, &error) { return }
        }
        try? FileManager.default.removeItem(at: dest)
        try write(try image(url), to: dest, type: type, quality: 0.95)
    }

    /// Ghép ảnh theo chiều dọc hoặc ngang thành một PNG.
    static func stitch(_ urls: [URL], vertical: Bool, to dest: URL) throws {
        let images = try urls.map { try image($0) }
        // Đưa mọi ảnh về cùng bề rộng (dọc) hoặc cùng chiều cao (ngang), lấy cỡ nhỏ nhất cho gọn.
        let common = vertical ? images.map(\.width).min() ?? 1 : images.map(\.height).min() ?? 1
        let sizes = images.map { img -> CGSize in
            vertical ? CGSize(width: common, height: img.height * common / max(img.width, 1))
                : CGSize(width: img.width * common / max(img.height, 1), height: common)
        }
        let total = vertical ? CGSize(width: CGFloat(common), height: sizes.map(\.height).reduce(0, +))
            : CGSize(width: sizes.map(\.width).reduce(0, +), height: CGFloat(common))
        guard let ctx = CGContext(data: nil, width: Int(total.width), height: Int(total.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.unwritable }
        ctx.interpolationQuality = .high
        var offset: CGFloat = vertical ? total.height : 0
        for (img, size) in zip(images, sizes) {
            if vertical {
                offset -= size.height
                ctx.draw(img, in: CGRect(x: 0, y: offset, width: size.width, height: size.height))
            } else {
                ctx.draw(img, in: CGRect(x: offset, y: 0, width: size.width, height: size.height))
                offset += size.width
            }
        }
        guard let out = ctx.makeImage() else { throw Failure.unwritable }
        try write(out, to: dest, type: .png)
    }

    static func pdf(from urls: [URL], to dest: URL) throws {
        let doc = PDFDocument()
        for url in urls {
            let img = NSImage(cgImage: try image(url), size: .zero)
            if let page = PDFPage(image: img) { doc.insert(page, at: doc.pageCount) }
        }
        guard doc.write(to: dest) else { throw Failure.unwritable }
    }

    /// Nhận diện chữ (tiếng Việt + tiếng Anh nếu máy hỗ trợ).
    static func recognizeText(_ url: URL) throws -> String {
        let img = try image(url, maxPixel: 4096)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        request.recognitionLanguages = ["vi-VT", "en-US"].filter(supported.contains)
        try VNImageRequestHandler(cgImage: img).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
