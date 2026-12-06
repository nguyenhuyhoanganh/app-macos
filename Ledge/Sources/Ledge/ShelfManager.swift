import AppKit
import LedgeCore

/// Kệ đã đóng, lưu lại để mở lại từ menu bar.
struct RecentShelf: Codable, Identifiable {
    var id = UUID()
    var name: String
    var paths: [String]
    var closedAt: Date

    var existingURLs: [URL] {
        paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}

@MainActor
final class ShelfManager: ObservableObject {
    static let shared = ShelfManager()

    @Published private(set) var controllers: [ShelfWindowController] = []
    /// Đang có một thao tác kéo file ở bất kỳ app nào (để hiện Instant Actions).
    @Published var isDraggingFiles = false
    @Published private(set) var recents: [RecentShelf] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Prefs.recentShelves),
           let saved = try? JSONDecoder().decode([RecentShelf].self, from: data) {
            recents = saved
        }
    }

    var shelves: [Shelf] { controllers.map(\.shelf) }

    // MARK: Tạo / đóng kệ

    @discardableResult
    func newShelf(urls: [URL] = [], name: String? = nil, near cursor: NSPoint? = nil) -> Shelf {
        let shelf = Shelf()
        shelf.customName = name
        shelf.add(urls)
        let controller = ShelfWindowController(shelf: shelf, manager: self)
        let point = cursor ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = ShelfPlacement.frame(size: controller.fittingSize, cursor: point, visible: visible,
                                         mode: Prefs.placementMode, occupied: controllers.map(\.panel.frame))
        controllers.append(controller)
        controller.show(at: frame)
        return shelf
    }

    func close(_ shelf: Shelf) {
        guard let index = controllers.firstIndex(where: { $0.shelf === shelf }) else { return }
        let controller = controllers.remove(at: index)
        remember(shelf)
        Thumbnails.shared.forget(shelf.urls)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            controller.panel.animator().alphaValue = 0
        }, completionHandler: {
            controller.panel.orderOut(nil)
        })
    }

    func closeAll() { shelves.forEach(close) }

    /// Sau khi kéo file ra khỏi kệ: bỏ mục đã bị chuyển đi; kệ trống (và không ghim) thì đóng.
    /// Finder có thể chuyển file sau khi phiên kéo kết thúc một chút, nên kiểm tra lại lần nữa.
    func dragEnded(from shelf: Shelf) {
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

    // MARK: Kệ gần đây

    private func remember(_ shelf: Shelf) {
        guard !shelf.items.isEmpty else { return }
        let entry = RecentShelf(name: shelf.displayName, paths: shelf.urls.map(\.path), closedAt: Date())
        recents.insert(entry, at: 0)
        recents = Array(recents.prefix(10))
        saveRecents()
    }

    func reopen(_ recent: RecentShelf) {
        let urls = recent.existingURLs
        guard !urls.isEmpty else {
            recents.removeAll { $0.id == recent.id }
            saveRecents()
            NSSound.beep()
            return
        }
        recents.removeAll { $0.id == recent.id }
        saveRecents()
        newShelf(urls: urls, name: recent.name)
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
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: Prefs.recentShelves)
        }
    }

    // MARK: Kệ từ clipboard

    func newShelfFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            newShelf(urls: urls, name: "Clipboard")
            return
        }
        let dir = Drops.freshFolder()
        if let image = NSImage(pasteboard: pb), let file = try? Drops.writePNG(image, into: dir, name: "Clipboard Image") {
            newShelf(urls: [file], name: "Clipboard")
        } else if let text = pb.string(forType: .string), !text.isEmpty {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let file: URL?
            if let link = URL(string: trimmed), let scheme = link.scheme, ["http", "https"].contains(scheme) {
                file = try? Drops.writeWebloc(link, into: dir)
            } else {
                file = try? Drops.writeText(text, into: dir)
            }
            if let file { newShelf(urls: [file], name: "Clipboard") }
        } else {
            NSSound.beep()
        }
    }
}
