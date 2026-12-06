import Foundation

/// Luật theo dõi thư mục: file mới xuất hiện trong thư mục thì tự lên kệ.
public struct FolderRule: Codable, Identifiable, Hashable, Sendable {
    public enum Target: String, Codable, Sendable, CaseIterable {
        /// Mỗi file mới một kệ riêng.
        case newShelfEach
        /// Gom vào cùng một kệ của luật này (mở lại nếu đã đóng).
        case sameShelf
    }

    public var id = UUID()
    public var path: String
    public var enabled = true
    public var includeSubfolders = false
    /// Phần mở rộng được nhận (chữ thường, không dấu chấm). Rỗng = mọi loại file.
    public var extensions: [String] = []
    public var target: Target = .sameShelf

    public init(path: String, includeSubfolders: Bool = false, extensions: [String] = [],
                target: Target = .sameShelf) {
        self.path = path
        self.includeSubfolders = includeSubfolders
        self.extensions = extensions
        self.target = target
    }

    /// Đuôi file tạm của trình duyệt / app đang ghi dở: bỏ qua cho tới khi thành file thật.
    public static let temporaryExtensions: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "opdownload"]

    public func matches(_ filePath: String) -> Bool {
        let folder = (path as NSString).standardizingPath
        let file = (filePath as NSString).standardizingPath
        guard file.hasPrefix(folder + "/") else { return false }
        let relative = String(file.dropFirst(folder.count + 1))
        let parts = relative.split(separator: "/")
        guard let name = parts.last, !parts.isEmpty else { return false }
        if !includeSubfolders && parts.count > 1 { return false }
        // Bỏ file ẩn và mọi thứ nằm trong thư mục ẩn hoặc gói (.app…).
        if parts.contains(where: { $0.hasPrefix(".") }) { return false }
        let ext = (String(name) as NSString).pathExtension.lowercased()
        if Self.temporaryExtensions.contains(ext) { return false }
        if extensions.isEmpty { return true }
        return extensions.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")) }.contains(ext)
    }

    /// "png, JPG .heic" → ["png", "jpg", "heic"]
    public static func parseExtensions(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == " " })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased() }
            .filter { !$0.isEmpty }
    }
}
