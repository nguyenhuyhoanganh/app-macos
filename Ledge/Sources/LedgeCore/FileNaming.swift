import Foundation

public enum FileNaming {
    /// URL chưa tồn tại trong `dir`: "name.ext", rồi "name 2.ext", "name 3.ext"…
    public static func uniqueURL(in dir: URL, name: String, ext: String) -> URL {
        let base = sanitize(name)
        func make(_ n: Int) -> URL {
            let stem = n == 1 ? base : "\(base) \(n)"
            return ext.isEmpty ? dir.appendingPathComponent(stem) : dir.appendingPathComponent(stem).appendingPathExtension(ext)
        }
        var n = 1
        while FileManager.default.fileExists(atPath: make(n).path) { n += 1 }
        return make(n)
    }

    public static func sanitize(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Untitled" : String(cleaned.prefix(120))
    }

    public static func summary(count: Int, bytes: Int64?,
                               items label: (Int) -> String = { $0 == 1 ? "1 item" : "\($0) items" }) -> String {
        let items = label(count)
        guard let bytes, bytes > 0 else { return items }
        return items + " · " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Tên gợi ý cho kệ: tên thư mục chung nếu mọi mục cùng một thư mục cha.
    public static func suggestedShelfName(for urls: [URL]) -> String? {
        let parents = Set(urls.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        guard parents.count == 1, let only = parents.first else { return nil }
        let name = (only as NSString).lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }
}
