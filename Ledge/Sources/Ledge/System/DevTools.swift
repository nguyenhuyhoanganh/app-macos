import AppKit

/// Công cụ khi phát triển (không dùng trong lúc chạy bình thường):
/// - `Ledge --demo [file…] --snapshot <out.png> [--expanded] [--actions]`: mở một kệ rồi chụp cửa sổ kệ.
/// - `Ledge --action <id> <file…>`: chạy một hành động trên các file, in file kết quả rồi thoát.
/// - `Ledge --settings-snapshot <out.png> [pane]`: mở Settings ở một mục rồi chụp cửa sổ.
/// App được chụp cửa sổ của chính nó mà không cần quyền Screen Recording.
@MainActor
enum DevTools {
    static var args: [String] { CommandLine.arguments }

    static func value(after flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func runIfRequested(manager: ShelfManager) {
        guard let out = value(after: "--snapshot") else { return }
        if args.contains("--expanded") { manager.shelves.last?.expanded = true }
        if args.contains("--actions") { manager.setDragging(true) }
        if args.contains("--recent") { manager.shelves.last?.optionHeld = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard let panel = manager.controllers.last?.panel else { return }
            snapshot(windowNumber: panel.windowNumber, to: URL(fileURLWithPath: out))
        }
    }

    /// Trả về true nếu đã xử lý một lệnh dev không cần giao diện thường.
    static func runCommandLine(manager: ShelfManager) -> Bool {
        if let id = value(after: "--action"), let i = args.firstIndex(of: id) {
            let files = args[(i + 1)...].prefix { !$0.hasPrefix("--") }.map { URL(fileURLWithPath: $0) }
            guard let action = Actions.action(id) else { print("unknown action \(id)"); exit(2) }
            let shelf = manager.newShelf(urls: files)
            let before = Set(shelf.urls)
            Actions.run(action, on: shelf.items, shelf: shelf)
            Task { @MainActor in
                for _ in 0..<120 {
                    try? await Task.sleep(for: .milliseconds(250))
                    if shelf.busy == nil && (Set(shelf.urls) != before || shelf.notice != nil) { break }
                }
                for url in shelf.urls where !before.contains(url) { print("output: \(url.path)") }
                if let notice = shelf.notice { print("notice: \(notice)") }
                fflush(stdout)
                exit(0)
            }
            return true
        }
        if let out = value(after: "--settings-snapshot") {
            if let i = args.firstIndex(of: out), i + 1 < args.count, !args[i + 1].hasPrefix("--") {
                SettingsView.initialPane = args[i + 1]
            }
            SettingsWindowController.shared.show()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if let w = SettingsWindowController.shared.window {
                    snapshot(windowNumber: w.windowNumber, to: URL(fileURLWithPath: out))
                }
                exit(0)
            }
            return true
        }
        return false
    }

    /// CGWindowListCreateImage đã bị bỏ khỏi SDK mới nhưng vẫn có trong CoreGraphics;
    /// gọi qua dlsym để chụp đúng một cửa sổ của chính app.
    static func snapshot(windowNumber: Int, to url: URL) {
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
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        print("snapshot: wrote \(url.path)")
        fflush(stdout)
    }
}
