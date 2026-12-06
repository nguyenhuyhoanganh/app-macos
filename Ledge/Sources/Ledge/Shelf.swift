import AppKit
import LedgeCore
import UniformTypeIdentifiers

/// Một mục trên kệ: chỉ giữ tham chiếu tới file gốc, không sao chép.
struct ShelfItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let addedAt = Date()
    let size: Int64?
    let kind: String
    let isDirectory: Bool

    init(url: URL) {
        self.url = url
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .localizedTypeDescriptionKey])
        isDirectory = values?.isDirectory ?? false
        size = isDirectory ? nil : values?.fileSize.map(Int64.init)
        kind = values?.localizedTypeDescription ?? url.pathExtension.uppercased()
    }

    var name: String { url.lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }
}

enum ShelfSort: String, CaseIterable, Identifiable {
    case dateAdded, name, kind, size
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dateAdded: "Date Added"
        case .name: "Name"
        case .kind: "Kind"
        case .size: "Size"
        }
    }
}

enum ShelfLayout: String { case grid, list }

@MainActor
final class Shelf: ObservableObject, Identifiable {
    let id = UUID()
    @Published var items: [ShelfItem] = []
    @Published var customName: String?
    @Published var pinned = false
    @Published var expanded = false
    @Published var targeted = false
    /// Hiện Instant Actions thêm một lúc sau khi thả file.
    @Published var actionsLingering = false
    @Published var selection: Set<UUID> = []
    @Published var sort: ShelfSort = .dateAdded
    @Published var layout: ShelfLayout = .grid
    /// Đang chạy một tác vụ dài (vd. nén) — hiện nhãn này trên kệ.
    @Published var busy: String?

    private var lingerTask: Task<Void, Never>?

    var urls: [URL] { items.map(\.url) }

    var displayName: String {
        if let customName, !customName.isEmpty { return customName }
        if items.isEmpty { return "New Shelf" }
        return FileNaming.suggestedShelfName(for: urls) ?? "Shelf"
    }

    var summary: String {
        let sizes = items.compactMap(\.size)
        return FileNaming.summary(count: items.count, bytes: sizes.isEmpty ? nil : sizes.reduce(0, +))
    }

    var sortedItems: [ShelfItem] {
        switch sort {
        case .dateAdded: items
        case .name: items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .kind: items.sorted { ($0.kind, $0.name) < ($1.kind, $1.name) }
        case .size: items.sorted { ($0.size ?? -1) > ($1.size ?? -1) }
        }
    }

    /// Mục đang chọn; chưa chọn gì thì là cả kệ.
    var selectedOrAll: [ShelfItem] {
        let picked = items.filter { selection.contains($0.id) }
        return picked.isEmpty ? items : picked
    }

    func add(_ newURLs: [URL]) {
        let known = Set(items.map { $0.url.standardizedFileURL.path })
        var seen = known
        for url in newURLs {
            let path = url.standardizedFileURL.path
            guard !seen.contains(path) else { continue }
            seen.insert(path)
            items.append(ShelfItem(url: url.standardizedFileURL))
        }
    }

    func remove(ids: Set<UUID>) {
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
    }

    /// Bỏ những mục mà file gốc đã bị chuyển đi hoặc xoá (vd. sau khi kéo ra Finder).
    func removeMissing() {
        let gone = Set(items.filter { !$0.exists }.map(\.id))
        if !gone.isEmpty { remove(ids: gone) }
    }

    func lingerActions(for seconds: Double = 4) {
        lingerTask?.cancel()
        actionsLingering = true
        lingerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.actionsLingering = false
        }
    }
}
