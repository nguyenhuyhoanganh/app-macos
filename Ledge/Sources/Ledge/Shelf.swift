import AppKit
import LedgeCore
import SwiftUI
import UniformTypeIdentifiers

/// Một mục trên kệ: chỉ giữ tham chiếu tới file gốc, không sao chép.
struct ShelfItem: Identifiable, Hashable {
    let id: UUID
    let url: URL
    let addedAt: Date
    let size: Int64?
    let kind: String
    let isDirectory: Bool
    let contentType: UTType?

    init(url: URL, id: UUID = UUID(), addedAt: Date = Date()) {
        self.id = id
        self.url = url
        self.addedAt = addedAt
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .localizedTypeDescriptionKey,
                                                       .contentTypeKey])
        isDirectory = values?.isDirectory ?? false
        size = isDirectory ? nil : values?.fileSize.map(Int64.init)
        kind = values?.localizedTypeDescription ?? url.pathExtension.uppercased()
        contentType = values?.contentType
    }

    /// Cùng mục (giữ id, thời điểm thêm) nhưng trỏ tới đường dẫn mới, vd. sau khi đổi tên.
    func moved(to url: URL) -> ShelfItem { ShelfItem(url: url, id: id, addedAt: addedAt) }

    var name: String { url.lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }
    var isImage: Bool { contentType?.conforms(to: .image) ?? false }
    var isPDF: Bool { contentType?.conforms(to: .pdf) ?? false }
    var isText: Bool { contentType?.conforms(to: .text) ?? false }
}

enum ShelfSort: String, CaseIterable, Identifiable {
    case dateAdded, name, kind, size
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dateAdded: L("Date Added")
        case .name: L("Name")
        case .kind: L("Kind")
        case .size: L("Size")
        }
    }
}

enum ShelfLayout: String { case grid, list }

/// Màu nhận diện kệ (tô nhẹ lên lớp kính).
enum ShelfColor: String, CaseIterable, Identifiable, Codable {
    case blue, purple, pink, red, orange, yellow, green, teal, graphite
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .blue: Color(red: 0.04, green: 0.52, blue: 1)
        case .purple: Color(red: 0.62, green: 0.36, blue: 0.96)
        case .pink: Color(red: 0.98, green: 0.32, blue: 0.6)
        case .red: Color(red: 1, green: 0.27, blue: 0.23)
        case .orange: Color(red: 1, green: 0.58, blue: 0.0)
        case .yellow: Color(red: 1, green: 0.8, blue: 0.0)
        case .green: Color(red: 0.2, green: 0.78, blue: 0.35)
        case .teal: Color(red: 0.19, green: 0.69, blue: 0.78)
        case .graphite: Color(white: 0.55)
        }
    }
    var title: String {
        switch self {
        case .blue: L("Blue")
        case .purple: L("Purple")
        case .pink: L("Pink")
        case .red: L("Red")
        case .orange: L("Orange")
        case .yellow: L("Yellow")
        case .green: L("Green")
        case .teal: L("Teal")
        case .graphite: L("Graphite")
        }
    }
}

@MainActor
final class Shelf: ObservableObject, Identifiable {
    let id: UUID
    @Published var items: [ShelfItem] = []
    @Published var customName: String?
    @Published var pinned = false
    @Published var expanded = false
    @Published var targeted = false
    @Published var color: ShelfColor?
    /// Mép màn hình kệ đang gắn vào (nil = nổi tự do).
    @Published var dockEdge: ShelfSnapping.Edge?
    /// Kệ gắn mép đang thu vào, chỉ ló một dải.
    @Published var retracted = false
    /// Đang giữ ⌥ khi kệ là cửa sổ key: hiện các hành động vừa dùng.
    @Published var optionHeld = false
    /// Hiện Instant Actions thêm một lúc sau khi thả file.
    @Published var actionsLingering = false
    @Published var selection: Set<UUID> = []
    @Published var sort: ShelfSort = .dateAdded
    @Published var layout: ShelfLayout = .grid
    /// Đang chạy một tác vụ dài (vd. nén) — hiện nhãn này trên kệ.
    @Published var busy: String?
    /// Thông báo ngắn hiện trên kệ (vd. "Đã chép chữ"), tự ẩn.
    @Published var notice: String?
    private var noticeTask: Task<Void, Never>?

    func flash(_ message: String) {
        noticeTask?.cancel()
        notice = message
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    /// Kệ gom file của một luật theo dõi thư mục / ảnh chụp màn hình.
    var sourceKey: String?
    var receivedFirstDrop = false
    private var selectionAnchor: UUID?
    private var lingerTask: Task<Void, Never>?

    init(id: UUID = UUID()) { self.id = id }

    var urls: [URL] { items.map(\.url) }

    var displayName: String {
        if let customName, !customName.isEmpty { return customName }
        if items.isEmpty { return L("New Shelf") }
        return FileNaming.suggestedShelfName(for: urls) ?? L("Shelf")
    }

    var summary: String {
        let sizes = items.compactMap(\.size)
        return FileNaming.summary(count: items.count, bytes: sizes.isEmpty ? nil : sizes.reduce(0, +),
                                  items: itemsLabel)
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
        var seen = Set(items.map { $0.url.standardizedFileURL.path })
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

    /// Thay đường dẫn của các mục (sau khi đổi tên / chuyển thư mục).
    func replace(_ moves: [UUID: URL]) {
        items = items.map { item in moves[item.id].map { item.moved(to: $0) } ?? item }
    }

    /// Bỏ những mục mà file gốc đã bị chuyển đi hoặc xoá (vd. sau khi kéo ra Finder).
    func removeMissing() {
        let gone = Set(items.filter { !$0.exists }.map(\.id))
        if !gone.isEmpty { remove(ids: gone) }
    }

    /// Chọn mục theo kiểu Finder: click, ⌘-click (bật/tắt), ⇧-click (chọn liền một dãy).
    func select(_ item: ShelfItem, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
            selectionAnchor = item.id
        } else if modifiers.contains(.shift), let anchor = selectionAnchor {
            let order = sortedItems.map(\.id)
            if let a = order.firstIndex(of: anchor), let b = order.firstIndex(of: item.id) {
                selection.formUnion(order[min(a, b)...max(a, b)])
            } else {
                selection.insert(item.id)
            }
        } else {
            selection = [item.id]
            selectionAnchor = item.id
        }
    }

    func selectAll() {
        selection = Set(items.map(\.id))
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
