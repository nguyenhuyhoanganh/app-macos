import AppKit

/// Công cụ khi phát triển: `Ledge --demo [file…] --snapshot <out.png> [--expanded]`
/// mở một kệ, chụp chính cửa sổ kệ (app được chụp cửa sổ của mình mà không cần quyền
/// Screen Recording) rồi ghi PNG. Không dùng trong lúc chạy bình thường.
@MainActor
enum DevTools {
    static func runIfRequested(manager: ShelfManager) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let out = URL(fileURLWithPath: args[i + 1])
        if args.contains("--expanded") { manager.shelves.last?.expanded = true }
        if args.contains("--actions") { manager.setDragging(true) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard let panel = manager.controllers.last?.panel else { return }
            snapshot(windowNumber: panel.windowNumber, to: out)
        }
    }

    /// CGWindowListCreateImage đã bị bỏ khỏi SDK mới nhưng vẫn có trong CoreGraphics;
    /// gọi qua dlsym để chụp đúng một cửa sổ của chính app.
    private static func snapshot(windowNumber: Int, to url: URL) {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let handle = dlopen(nil, RTLD_NOW), let sym = dlsym(handle, "CGWindowListCreateImage") else {
            print("snapshot: CGWindowListCreateImage unavailable")
            return
        }
        let create = unsafeBitCast(sym, to: Fn.self)
        // kCGWindowListOptionIncludingWindow = 8; kCGWindowImageBoundsIgnoreFraming | BestResolution = 1 | 8
        guard let image = create(.null, 8, UInt32(windowNumber), 1 | 8)?.takeRetainedValue() else {
            print("snapshot: capture failed")
            return
        }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("snapshot: wrote \(url.path)")
    }
}
