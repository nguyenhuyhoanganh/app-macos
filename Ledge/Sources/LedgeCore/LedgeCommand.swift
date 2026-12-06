import Foundation

/// Lệnh từ URL scheme `ledge://` (Alfred, Raycast, Shortcuts, Share Extension, widget…).
///
/// - `ledge://new[?name=…]`               kệ trống
/// - `ledge://clipboard`                   kệ từ clipboard
/// - `ledge://reopen[?id=<uuid>]`          mở lại kệ vừa đóng / kệ gần đây theo id
/// - `ledge://add?path=…&path=…[&text=…][&url=…][&last=1][&name=…]`
/// - `ledge://capture?mode=area|window|screen`
/// - `ledge://close-all`, `ledge://settings`
public enum LedgeCommand: Equatable, Sendable {
    case newShelf(name: String?)
    case clipboard
    case reopenLast
    case reopen(UUID)
    case add(paths: [String], texts: [String], links: [URL], toLastShelf: Bool, name: String?)
    case capture(CaptureMode)
    case closeAll
    case settings

    public enum CaptureMode: String, Sendable, CaseIterable { case area, window, screen }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == "ledge" else { return nil }
        let host = (url.host() ?? url.path()).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func all(_ key: String) -> [String] { items.filter { $0.name == key }.compactMap(\.value) }
        func first(_ key: String) -> String? { all(key).first }

        switch host {
        case "new", "": self = .newShelf(name: first("name"))
        case "clipboard": self = .clipboard
        case "reopen":
            if let id = first("id").flatMap(UUID.init(uuidString:)) { self = .reopen(id) } else { self = .reopenLast }
        case "add":
            let paths = all("path").map { ($0 as NSString).expandingTildeInPath }
            let links = all("url").compactMap(URL.init(string:))
            let texts = all("text")
            guard !(paths.isEmpty && links.isEmpty && texts.isEmpty) else { return nil }
            let last = ["1", "true", "yes"].contains(first("last")?.lowercased() ?? "")
            self = .add(paths: paths, texts: texts, links: links, toLastShelf: last, name: first("name"))
        case "capture":
            self = .capture(CaptureMode(rawValue: first("mode") ?? "area") ?? .area)
        case "close-all", "closeall": self = .closeAll
        case "settings", "preferences": self = .settings
        default: return nil
        }
    }

    /// Tạo URL `ledge://add?path=…` cho một danh sách file.
    public static func addURL(paths: [String], toLastShelf: Bool = false) -> URL? {
        var c = URLComponents()
        c.scheme = "ledge"
        c.host = "add"
        c.queryItems = paths.map { URLQueryItem(name: "path", value: $0) }
            + (toLastShelf ? [URLQueryItem(name: "last", value: "1")] : [])
        return c.url
    }
}
