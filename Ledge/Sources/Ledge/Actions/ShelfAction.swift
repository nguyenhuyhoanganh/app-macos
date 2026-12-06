import AppKit
import LedgeCore
import UniformTypeIdentifiers

enum ActionGroup: String, CaseIterable {
    case share, file, image, pdf
    var title: String {
        switch self {
        case .share: L("Share")
        case .file: L("File")
        case .image: L("Image")
        case .pdf: L("PDF")
        }
    }
}

enum ActionOutcome {
    case done
    /// File mới tạo ra: được đặt lên kệ.
    case outputs([URL])
    case cancelled
}

/// Một hành động chạy trên các mục của kệ (Instant Actions, menu chuột phải, phím tắt trong kệ, ⌥).
struct ShelfAction: Identifiable {
    let id: String
    let titleKey: String
    let symbol: String
    let group: ActionGroup
    /// Mục nào hành động này dùng được.
    var accepts: (ShelfItem) -> Bool = { _ in true }
    var minCount = 1
    /// Chạy lâu: hiện "đang xử lý" trên kệ.
    var long = false
    let run: @MainActor ([ShelfItem], Shelf) async throws -> ActionOutcome

    var title: String { L(titleKey) }
    /// Tên ngắn cho ô Instant Actions (ô hẹp).
    var tileTitle: String {
        id == "reveal" ? "Finder" : title.replacingOccurrences(of: "…", with: "")
    }

    func applicable(_ items: [ShelfItem]) -> [ShelfItem] { items.filter(accepts) }
    func isAvailable(for items: [ShelfItem]) -> Bool { applicable(items).count >= minCount }
}

@MainActor
enum Actions {
    static let all: [ShelfAction] = ShareActions.all + FileActions.all + ImageActions.all + PDFActions.all

    static func action(_ id: String) -> ShelfAction? { all.first { $0.id == id } }

    /// Chạy một hành động trên các mục (lọc theo loại file), báo lỗi ngay trên kệ.
    static func run(_ action: ShelfAction, on items: [ShelfItem], shelf: Shelf) {
        let usable = action.applicable(items)
        guard usable.count >= action.minCount else {
            NSSound.beep()
            shelf.flash(LF("“%@” doesn't work with these items", action.title))
            return
        }
        Task { @MainActor in
            if action.long { shelf.busy = action.title + "…" }
            defer { if action.long { shelf.busy = nil } }
            do {
                switch try await action.run(usable, shelf) {
                case .done:
                    recordUse(action)
                case let .outputs(urls):
                    recordUse(action)
                    shelf.add(urls)
                    if !urls.isEmpty { shelf.flash(urls.count == 1 ? L("1 new file added") : LF("%d new files added", urls.count)) }
                case .cancelled:
                    break
                }
            } catch {
                NSSound.beep()
                shelf.flash(LF("Couldn't %@: %@", action.title, error.localizedDescription))
            }
        }
    }

    static func run(_ action: ShelfAction, urls: [URL], shelf: Shelf) {
        run(action, on: urls.map { ShelfItem(url: $0) }, shelf: shelf)
    }

    private static func recordUse(_ action: ShelfAction) {
        var recent = Prefs.recentActions.filter { $0 != action.id }
        recent.insert(action.id, at: 0)
        Prefs.recentActions = recent
    }

    static var recent: [ShelfAction] { Prefs.recentActions.compactMap(action) }
    static var instant: [ShelfAction] { Prefs.instantActions.compactMap(action) }
}

/// Nơi ghi file kết quả: thư mục chọn trong Settings, hoặc cạnh file gốc (nếu ghi được),
/// hoặc thư mục tạm của Ledge.
enum Outputs {
    static func folder(near source: URL?) -> URL {
        if let custom = Prefs.outputFolderURL { return custom }
        if let dir = source?.deletingLastPathComponent(), FileManager.default.isWritableFile(atPath: dir.path),
           !dir.path.hasPrefix("/Applications"), !dir.path.hasPrefix("/System") {
            return dir
        }
        return Drops.freshFolder()
    }

    static func url(near source: URL?, name: String, ext: String) -> URL {
        FileNaming.uniqueURL(in: folder(near: source), name: name, ext: ext)
    }

    static func stem(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }
}

extension ShelfItem {
    var isImageFile: Bool { isImage && !isDirectory }
}
