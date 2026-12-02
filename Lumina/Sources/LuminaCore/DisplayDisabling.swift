/// Một màn Lumina đã tắt hẳn (như gập MacBook): biến khỏi danh sách màn của macOS cho tới khi bật lại,
/// nên phải tự nhớ ID và tên để còn hiện nút bật lại.
public struct DisabledDisplay: Codable, Hashable, Sendable {
    public let id: UInt32
    public let name: String
    public let isBuiltIn: Bool

    public init(id: UInt32, name: String, isBuiltIn: Bool) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
    }
}

/// Quy tắc an toàn khi tắt/bật màn — không gọi hệ thống.
public enum DisplayDisabling {
    /// Chỉ tắt được màn đang bật khi vẫn còn ít nhất một màn khác đang bật.
    public static func canDisable(_ id: UInt32, active: [UInt32]) -> Bool {
        active.contains(id) && active.count >= 2
    }

    /// Không còn màn nào đang bật (vd rút màn ngoài khi màn tích hợp đang tắt): bật lại hết.
    public static func mustReenable(active: [UInt32], disabled: [DisabledDisplay]) -> [DisabledDisplay] {
        active.isEmpty ? disabled : []
    }

    /// Bỏ những màn đã sáng lại từ ngoài Lumina (System Settings, đăng xuất, khởi động lại máy).
    public static func stillDisabled(_ disabled: [DisabledDisplay], online: [UInt32]) -> [DisabledDisplay] {
        disabled.filter { !online.contains($0.id) }
    }
}
