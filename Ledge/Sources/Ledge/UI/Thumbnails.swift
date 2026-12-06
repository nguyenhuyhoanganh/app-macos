import AppKit
import QuickLookThumbnailing
import SwiftUI

/// Bộ đệm ảnh thu nhỏ Quick Look. Dùng NSCache nên hệ thống tự thu hồi khi thiếu bộ nhớ;
/// ảnh chỉ tạo khi kệ thật sự hiển thị mục đó, ở cỡ vừa đủ cho kệ (128 pt @2x).
@MainActor
final class Thumbnails {
    static let shared = Thumbnails()
    private let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 300
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    func image(for url: URL) async -> NSImage {
        if let hit = cached(url) { return hit }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 128, height: 128),
                                                   scale: 2, representationTypes: .all)
        let image: NSImage = await withCheckedContinuation { cont in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                cont.resume(returning: rep?.nsImage ?? NSWorkspace.shared.icon(forFile: url.path))
            }
        }
        let px = image.representations.first.map { $0.pixelsWide * $0.pixelsHigh * 4 } ?? 256 * 256 * 4
        cache.setObject(image, forKey: url as NSURL, cost: px)
        return image
    }

    func forget(_ urls: [URL]) {
        urls.forEach { cache.removeObject(forKey: $0 as NSURL) }
    }
}

struct ThumbnailView: View {
    let url: URL
    @ViewState private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
                    .opacity(0.6)
            }
        }
        .task(id: url) { image = await Thumbnails.shared.image(for: url) }
    }
}
