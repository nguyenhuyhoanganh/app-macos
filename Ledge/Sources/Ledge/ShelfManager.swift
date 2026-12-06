import AppKit
import LedgeCore
import WidgetKit

/// Kệ đã đóng, lưu lại để mở lại từ menu bar / widget.
struct RecentShelf: Codable, Identifiable {
    var id = UUID()
    var name: String
    var paths: [String]
    var closedAt: Date
    var color: ShelfColor?

    var existingURLs: [URL] {
        paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}

/// Kệ đang mở, lưu khi thoát app để mở lại lần sau.
struct SavedShelf: Codable {
    var id: UUID
    var name: String?
    var paths: [String]
    var pinned: Bool
    var color: ShelfColor?
    var dockEdge: ShelfSnapping.Edge?
    var origin: CGPoint
    var sourceKey: String?
}

@MainActor
final class ShelfManager: ObservableObject {
    static let shared = ShelfManager()

    @Published private(set) var controllers: [ShelfWindowController] = []
    /// Đang có một thao tác kéo file ở bất kỳ app nào (để hiện Instant Actions).
    @Published var isDraggingFiles = false
    @Published private(set) var recents: [RecentShelf] = []
    private(set) weak var lastActive: Shelf?
    private var colorCursor = 0

    private init() {
        recents = Prefs.decode([RecentShelf].self, Prefs.recentShelves) ?? []
    }

    var shelves: [Shelf] { controllers.map(\.shelf) }

    // MARK: Tạo / đóng kệ

    @discardableResult
    func newShelf(urls: [URL] = [], name: String? = nil, near cursor: NSPoint? = nil, id: UUID = UUID(),
                  color: ShelfColor? = nil, placement: ShelfPlacement.Mode? = nil) -> Shelf {
        let shelf = Shelf(id: id)
        shelf.customName = name
        shelf.add(urls)
        shelf.color = color ?? nextAutoColor()
        let controller = ShelfWindowController(shelf: shelf, manager: self)
        let point = cursor ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = ShelfPlacement.frame(size: controller.fittingSize, cursor: point, visible: visible,
                                         mode: placement ?? Prefs.placementMode,
                                         occupied: controllers.map(\.panel.frame))
        controllers.append(controller)
        controller.show(at: frame)
        lastActive = shelf
        if !urls.isEmpty { shelf.receivedFirstDrop = true }
        return shelf
    }

    private func nextAutoColor() -> ShelfColor? {
        guard Prefs.colorsShelves else { return nil }
        let palette = ShelfColor.allCases.filter { $0 != .graphite }
        defer { colorCursor += 1 }
        return palette[colorCursor % palette.count]
    }

    func close(_ shelf: Shelf) {
        guard let index = controllers.firstIndex(where: { $0.shelf === shelf }) else { return }
        let controller = controllers.remove(at: index)
        remember(shelf)
        Thumbnails.shared.forget(shelf.urls)
        if lastActive === shelf { lastActive = controllers.last?.shelf }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            controller.panel.animator().alphaValue = 0
        }, completionHandler: {
            controller.panel.orderOut(nil)
        })
    }

    func closeAll() { shelves.forEach(close) }

    func markActive(_ shelf: Shelf) { lastActive = shelf }

    func controller(for shelf: Shelf) -> ShelfWindowController? { controllers.first { $0.shelf === shelf } }

    /// File vừa được thả lên kệ.
    func received(_ urls: [URL], on shelf: Shelf) {
        shelf.add(urls)
        shelf.lingerActions()
        lastActive = shelf
        if !shelf.receivedFirstDrop {
            shelf.receivedFirstDrop = true
            if Prefs.retractsAfterFirstDrop, shelf.dockEdge == nil { controller(for: shelf)?.moveAside() }
        }
    }

    /// Sau khi kéo file ra khỏi kệ: bỏ mục đã bị chuyển đi; kệ trống (và không ghim) thì đóng.
    /// Finder có thể chuyển file sau khi phiên kéo kết thúc một chút, nên kiểm tra lại lần nữa.
    func dragEnded(from shelf: Shelf, operation: NSDragOperation) {
        if Prefs.closesAfterAnyDragOut, !operation.isEmpty, !shelf.pinned {
            close(shelf)
            return
        }
        let check = { [weak self, weak shelf] in
            guard let self, let shelf else { return }
            shelf.removeMissing()
            if shelf.items.isEmpty, !shelf.pinned, Prefs.closesWhenEmptied { self.close(shelf) }
        }
        check()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            check()
        }
    }

    func setDragging(_ dragging: Bool) {
        guard dragging != isDraggingFiles else { return }
        isDraggingFiles = dragging
    }

    /// Thêm vào kệ dùng gần nhất (mở kệ mới nếu chưa có).
    func addToLastActive(_ urls: [URL]) {
        guard !urls.isEmpty else { NSSound.beep(); return }
        if let shelf = lastActive ?? shelves.last {
            received(urls, on: shelf)
            controller(for: shelf)?.panel.orderFrontRegardless()
        } else {
            newShelf(urls: urls)
        }
    }

    /// Kệ gom file của một nguồn (luật thư mục, ảnh chụp màn hình); mở mới nếu đã đóng.
    func shelf(forSource key: String, name: String, placement: ShelfPlacement.Mode = .rightEdge) -> Shelf {
        if let existing = shelves.first(where: { $0.sourceKey == key }) { return existing }
        let shelf = newShelf(name: name, placement: placement)
        shelf.sourceKey = key
        return shelf
    }

    /// Áp lại cài đặt cho mọi kệ đang mở (Space…).
    func applyPrefs() {
        controllers.forEach { $0.panel.applySpaceBehavior() }
    }

    // MARK: Kệ gần đây

    private func remember(_ shelf: Shelf) {
        guard !shelf.items.isEmpty else { return }
        let entry = RecentShelf(name: shelf.displayName, paths: shelf.urls.map(\.path), closedAt: Date(),
                                color: shelf.color)
        recents.insert(entry, at: 0)
        recents = Array(recents.prefix(10))
        saveRecents()
    }

    func reopen(_ recent: RecentShelf) {
        let urls = recent.existingURLs
        recents.removeAll { $0.id == recent.id }
        saveRecents()
        guard !urls.isEmpty else { NSSound.beep(); return }
        newShelf(urls: urls, name: recent.name, color: recent.color)
    }

    func reopen(id: UUID) {
        if let r = recents.first(where: { $0.id == id }) { reopen(r) } else { NSSound.beep() }
    }

    func reopenLast() {
        guard let last = recents.first else { NSSound.beep(); return }
        reopen(last)
    }

    func clearRecents() {
        recents = []
        saveRecents()
    }

    private func saveRecents() {
        Prefs.encode(recents, Prefs.recentShelves)
        WidgetData.write(recents: recents)
    }

    // MARK: Giữ kệ khi thoát app

    func saveOpenShelves() {
        let saved = controllers.compactMap { c -> SavedShelf? in
            let s = c.shelf
            guard !s.items.isEmpty else { return nil }
            let f = c.panel.frame
            return SavedShelf(id: s.id, name: s.customName, paths: s.urls.map(\.path), pinned: s.pinned,
                              color: s.color, dockEdge: s.dockEdge, origin: CGPoint(x: f.minX, y: f.maxY),
                              sourceKey: s.sourceKey)
        }
        try? FileManager.default.createDirectory(at: Self.supportFolder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: Self.savedShelvesURL) }
    }

    func restoreShelves() {
        defer { try? FileManager.default.removeItem(at: Self.savedShelvesURL) }
        guard Prefs.restoresShelves, let data = try? Data(contentsOf: Self.savedShelvesURL),
              let saved = try? JSONDecoder().decode([SavedShelf].self, from: data) else { return }
        for s in saved {
            let urls = s.paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !urls.isEmpty else { continue }
            let shelf = newShelf(urls: urls, name: s.name, near: NSPoint(x: s.origin.x, y: s.origin.y), id: s.id,
                                 color: s.color)
            shelf.pinned = s.pinned
            shelf.sourceKey = s.sourceKey
            if let c = controller(for: shelf) {
                var f = c.panel.frame
                f.origin = NSPoint(x: s.origin.x, y: s.origin.y - f.height)
                c.show(at: f)
                if let edge = s.dockEdge { c.dock(edge) }
            }
        }
    }

    nonisolated static var supportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ledge")
    }

    nonisolated private static var savedShelvesURL: URL { supportFolder.appendingPathComponent("open-shelves.json") }

    // MARK: Clipboard, Services, URL scheme

    /// Đọc file / ảnh / link / chữ từ một pasteboard thành URL file.
    func urls(from pb: NSPasteboard) -> [URL] {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return urls
        }
        let dir = Drops.freshFolder()
        if let image = NSImage(pasteboard: pb), let file = try? Drops.writePNG(image, into: dir, name: L("Image")) {
            return [file]
        }
        if let text = pb.string(forType: .string), !text.isEmpty {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let link = URL(string: trimmed), let scheme = link.scheme, ["http", "https"].contains(scheme),
               let file = try? Drops.writeWebloc(link, into: dir) {
                return [file]
            }
            if let file = try? Drops.writeText(text, into: dir) { return [file] }
        }
        return []
    }

    func newShelfFromClipboard() {
        let urls = urls(from: .general)
        if urls.isEmpty { NSSound.beep() } else { newShelf(urls: urls, name: L("Clipboard")) }
    }

    func addClipboardToLastShelf() { addToLastActive(urls(from: .general)) }

    func handle(_ command: LedgeCommand) {
        switch command {
        case let .newShelf(name):
            newShelf(name: name)
        case .clipboard:
            newShelfFromClipboard()
        case .reopenLast:
            reopenLast()
        case let .reopen(id):
            reopen(id: id)
        case let .add(paths, texts, links, toLast, name):
            let dir = (texts.isEmpty && links.isEmpty) ? nil : Drops.freshFolder()
            var urls = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
            if let dir {
                urls += texts.compactMap { try? Drops.writeText($0, into: dir) }
                urls += links.compactMap { try? Drops.writeWebloc($0, into: dir) }
            }
            guard !urls.isEmpty else { NSSound.beep(); return }
            if toLast { addToLastActive(urls) } else { newShelf(urls: urls, name: name) }
        case let .capture(mode):
            Capture.run(mode)
        case .closeAll:
            closeAll()
        case .settings:
            SettingsWindowController.shared.show()
        }
    }
}

/// Dữ liệu cho widget "Kệ gần đây": file JSON mà widget (sandbox) được phép đọc.
enum WidgetData {
    struct Entry: Codable {
        var id: UUID
        var name: String
        var count: Int
        var closedAt: Date
        var color: String?
    }

    static var url: URL { ShelfManager.supportFolder.appendingPathComponent("widget.json") }

    @MainActor
    static func write(recents: [RecentShelf]) {
        let entries = recents.prefix(8).map {
            Entry(id: $0.id, name: $0.name, count: $0.paths.count, closedAt: $0.closedAt, color: $0.color?.rawValue)
        }
        try? FileManager.default.createDirectory(at: ShelfManager.supportFolder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: url, options: .atomic) }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
