import AppKit
import CoreServices
import LedgeCore

/// Theo dõi thư mục bằng FSEvents (mức file). Gom sự kiện của hệ thống mỗi 0,4 giây, không
/// thăm dò định kỳ, nên gần như không tốn gì khi thư mục đứng yên. Bỏ qua thay đổi do chính Ledge ghi.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onFiles: ([String]) -> Void

    init?(paths: [String], onFiles: @escaping ([String]) -> Void) {
        self.onFiles = onFiles
        guard !paths.isEmpty else { return nil }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagIgnoreSelf)
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            var files: [String] = []
            for i in 0..<count {
                let f = Int(eventFlags[i])
                let isFile = f & kFSEventStreamEventFlagItemIsFile != 0
                let created = f & (kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed) != 0
                let removed = f & kFSEventStreamEventFlagItemRemoved != 0
                if isFile, created, !removed, i < paths.count { files.append(paths[i]) }
            }
            if !files.isEmpty { watcher.onFiles(files) }
        }
        guard let s = FSEventStreamCreate(nil, callback, &context, paths as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.4, flags) else {
            return nil
        }
        stream = s
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}

/// Theo dõi thư mục theo luật và theo dõi ảnh chụp màn hình; file mới tự lên kệ.
@MainActor
final class Monitors {
    static let shared = Monitors()
    private var watcher: FolderWatcher?
    private var delivered: [String: Date] = [:]

    var rules: [FolderRule] {
        get { Prefs.decode([FolderRule].self, Prefs.folderRules) ?? [] }
        set { Prefs.encode(newValue, Prefs.folderRules); reload() }
    }

    /// Thư mục lưu ảnh chụp màn hình của macOS (mặc định là Desktop).
    static var screenshotFolder: URL {
        let configured = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        if let configured, !configured.isEmpty {
            return URL(fileURLWithPath: (configured as NSString).expandingTildeInPath)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    /// Dựng lại FSEvents stream từ luật hiện tại. Không có luật nào thì không chạy gì cả.
    func reload() {
        watcher = nil
        var paths = Set(rules.filter(\.enabled).map(\.path))
        if UserDefaults.standard.bool(forKey: Prefs.screenshotMonitoring) { paths.insert(Self.screenshotFolder.path) }
        watcher = FolderWatcher(paths: Array(paths)) { [weak self] files in
            MainActor.assumeIsolated { self?.handle(files) }
        }
    }

    private func handle(_ files: [String]) {
        let now = Date()
        delivered = delivered.filter { now.timeIntervalSince($0.value) < 60 }
        let fresh = Set(files).filter { delivered[$0] == nil && FileManager.default.fileExists(atPath: $0) }
        guard !fresh.isEmpty else { return }
        let manager = ShelfManager.shared
        var screenshots: [URL] = []
        var perRule: [UUID: [URL]] = [:]
        let screenshotsOn = UserDefaults.standard.bool(forKey: Prefs.screenshotMonitoring)
        let shotFolder = Self.screenshotFolder.standardizedFileURL.path

        for path in fresh.sorted() {
            let url = URL(fileURLWithPath: path)
            if screenshotsOn, url.deletingLastPathComponent().standardizedFileURL.path == shotFolder, Self.isScreenshot(url) {
                screenshots.append(url)
                delivered[path] = now
                continue
            }
            if let rule = rules.first(where: { $0.enabled && $0.matches(path) }) {
                perRule[rule.id, default: []].append(url)
                delivered[path] = now
            }
        }

        if !screenshots.isEmpty { Self.deliverScreenshots(screenshots) }
        for (id, urls) in perRule {
            guard let rule = rules.first(where: { $0.id == id }) else { continue }
            switch rule.target {
            case .sameShelf:
                let name = (rule.path as NSString).lastPathComponent
                manager.received(urls, on: manager.shelf(forSource: "rule:\(id)", name: name))
            case .newShelfEach:
                for url in urls { manager.newShelf(urls: [url], placement: .rightEdge) }
            }
        }
    }

    static func deliverScreenshots(_ urls: [URL]) {
        let manager = ShelfManager.shared
        if UserDefaults.standard.bool(forKey: Prefs.screenshotSameShelf) {
            manager.received(urls, on: manager.shelf(forSource: "screenshots", name: L("Screenshots")))
        } else {
            for url in urls { manager.newShelf(urls: [url], placement: .rightEdge) }
        }
        if UserDefaults.standard.bool(forKey: Prefs.screenshotCopyToClipboard), let last = urls.last,
           let image = NSImage(contentsOf: last) {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([image])
        }
    }

    /// Ảnh do `screencapture` tạo có cờ Spotlight `kMDItemIsScreenCapture` trong xattr.
    static func isScreenshot(_ url: URL) -> Bool {
        let name = "com.apple.metadata:kMDItemIsScreenCapture"
        if getxattr(url.path, name, nil, 0, 0, 0) > 0 { return true }
        let ext = url.pathExtension.lowercased()
        guard ["png", "jpg", "jpeg", "heic", "tiff", "pdf", "mov"].contains(ext) else { return false }
        let stem = url.deletingPathExtension().lastPathComponent.lowercased()
        return ["screenshot", "screen shot", "ảnh màn hình", "bildschirmfoto", "captura de pantalla", "截屏"]
            .contains { stem.hasPrefix($0) }
    }
}

/// Chụp màn hình bằng `screencapture` của hệ thống (vùng / cửa sổ / cả màn), rồi đặt lên kệ.
/// Lần đầu macOS sẽ hỏi quyền Ghi màn hình cho Ledge.
@MainActor
enum Capture {
    static func run(_ mode: LedgeCommand.CaptureMode) {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        let dest = FileNaming.uniqueURL(in: Drops.freshFolder(), name: "\(L("Screenshot")) \(stamp)", ext: "png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        switch mode {
        case .area: p.arguments = ["-i", "-x", dest.path]
        case .window: p.arguments = ["-i", "-W", "-o", "-x", dest.path]
        case .screen: p.arguments = ["-m", "-x", dest.path]
        }
        p.terminationHandler = { _ in
            DispatchQueue.main.async {
                guard FileManager.default.fileExists(atPath: dest.path) else { return } // người dùng bấm Esc
                MainActor.assumeIsolated { Monitors.deliverScreenshots([dest]) }
            }
        }
        try? p.run()
    }
}

/// Services menu: "Add to Ledge" và "Add to Last Ledge Shelf" (chuột phải › Services ở mọi app).
@MainActor
final class ServiceProvider: NSObject {
    @objc func addToLedge(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = ShelfManager.shared.urls(from: pboard)
        if urls.isEmpty { error.pointee = L("Nothing to add") as NSString; return }
        ShelfManager.shared.newShelf(urls: urls)
    }

    @objc func addToLastLedgeShelf(_ pboard: NSPasteboard, userData: String?,
                                   error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = ShelfManager.shared.urls(from: pboard)
        if urls.isEmpty { error.pointee = L("Nothing to add") as NSString; return }
        ShelfManager.shared.addToLastActive(urls)
    }
}
