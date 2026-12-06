import AppKit
import LedgeCore
import UniformTypeIdentifiers

/// Biến nội dung được thả vào (file, ảnh, link, chữ) thành URL file để đặt lên kệ.
/// Thứ gì không phải file thật thì được ghi ra thư mục tạm của Ledge.
enum Drops {
    static let acceptedTypes: [UTType] = [.fileURL, .image, .url, .plainText, .data]

    static var baseFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "Ledge")
            .appendingPathComponent("Drops")
    }

    /// Xoá các thư mục tạm cũ hơn `days` ngày (chạy nền, ưu tiên thấp, lúc khởi động).
    static func purgeOldFolders(olderThan days: Double = 7) {
        let base = baseFolder
        DispatchQueue.global(qos: .background).async {
            let fm = FileManager.default
            let cutoff = Date().addingTimeInterval(-days * 86_400)
            let folders = (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: [.creationDateKey])) ?? []
            for folder in folders {
                let created = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantFuture
                if created < cutoff { try? fm.removeItem(at: folder) }
            }
        }
    }

    /// ~/Library/Caches/com.hoanganh.ledge/Drops/<thời điểm>/
    static func freshFolder() -> URL {
        let base = baseFolder
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let dir = base.appendingPathComponent("\(stamp)-\(UUID().uuidString.prefix(6))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func urls(from providers: [NSItemProvider]) async -> [URL] {
        var result: [URL] = []
        var folder: URL?
        func dir() -> URL {
            if let folder { return folder }
            let f = freshFolder()
            folder = f
            return f
        }
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
               let url = await loadURL(provider), url.isFileURL {
                result.append((url as NSURL).filePathURL ?? url)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier),
                      let url = await copyFile(provider, type: .image, into: dir()) {
                result.append(url)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                      let url = await loadURL(provider) {
                if let file = try? writeWebloc(url, into: dir()) { result.append(file) }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                      let text = await loadText(provider) {
                if let file = try? writeText(text, into: dir()) { result.append(file) }
            } else if let type = provider.registeredTypeIdentifiers.compactMap(UTType.init).first,
                      let url = await copyFile(provider, type: type, into: dir()) {
                result.append(url)
            }
        }
        return result
    }

    // MARK: - Ghi nội dung ra file

    static func writeText(_ text: String, into dir: URL) throws -> URL {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Text"
        let url = FileNaming.uniqueURL(in: dir, name: String(firstLine.prefix(40)), ext: "txt")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func writeWebloc(_ link: URL, into dir: URL) throws -> URL {
        let name = link.host() ?? "Link"
        let url = FileNaming.uniqueURL(in: dir, name: name, ext: "webloc")
        let data = try PropertyListSerialization.data(fromPropertyList: ["URL": link.absoluteString],
                                                      format: .xml, options: 0)
        try data.write(to: url)
        return url
    }

    static func writePNG(_ image: NSImage, into dir: URL, name: String = "Image") throws -> URL {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let url = FileNaming.uniqueURL(in: dir, name: name, ext: "png")
        try png.write(to: url)
        return url
    }

    // MARK: - NSItemProvider → async

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url) }
        }
    }

    private static func loadText(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { cont in
            _ = provider.loadObject(ofClass: String.self) { text, _ in cont.resume(returning: text) }
        }
    }

    /// File representation chỉ sống trong callback, nên chép ngay vào thư mục tạm.
    private static func copyFile(_ provider: NSItemProvider, type: UTType, into dir: URL) async -> URL? {
        await withCheckedContinuation { cont in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { temp, _ in
                guard let temp else { return cont.resume(returning: nil) }
                let ext = temp.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "") : temp.pathExtension
                let stem = provider.suggestedName ?? temp.deletingPathExtension().lastPathComponent
                let dest = FileNaming.uniqueURL(in: dir, name: stem, ext: ext)
                do {
                    try FileManager.default.copyItem(at: temp, to: dest)
                    cont.resume(returning: dest)
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }
}
