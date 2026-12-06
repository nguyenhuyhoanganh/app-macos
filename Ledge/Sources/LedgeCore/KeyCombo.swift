import Foundation

/// Phím bổ trợ, độc lập với AppKit để test được.
public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let control = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let shift = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)

    /// Cờ Carbon cho `RegisterEventHotKey`.
    public var carbon: UInt32 {
        var v: UInt32 = 0
        if contains(.command) { v |= 256 }   // cmdKey
        if contains(.shift) { v |= 512 }     // shiftKey
        if contains(.option) { v |= 2048 }   // optionKey
        if contains(.control) { v |= 4096 }  // controlKey
        return v
    }

    /// Ký hiệu theo thứ tự chuẩn của macOS: ⌃⌥⇧⌘.
    public var symbols: String {
        var s = ""
        if contains(.control) { s += "⌃" }
        if contains(.option) { s += "⌥" }
        if contains(.shift) { s += "⇧" }
        if contains(.command) { s += "⌘" }
        return s
    }
}

/// Một tổ hợp phím: mã phím vật lý (virtual key code) + phím bổ trợ.
public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: KeyModifiers

    public init(keyCode: UInt16, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Phím tắt toàn cục phải có ít nhất một trong ⌘ ⌥ ⌃ (⇧ đơn lẻ dễ đụng gõ chữ),
    /// trừ phím F1–F20.
    public var isValidGlobal: Bool {
        !modifiers.intersection([.command, .option, .control]).isEmpty || Self.functionKeys.contains(keyCode)
    }

    public var display: String { modifiers.symbols + Self.keyName(keyCode) }

    /// Phím đơn trong kệ đã dùng sẵn (Space, ⌫, Esc…) không được gán lại.
    public static let reservedInShelf: Set<KeyCombo> = [
        KeyCombo(keyCode: 49, modifiers: []), KeyCombo(keyCode: 51, modifiers: []),
        KeyCombo(keyCode: 117, modifiers: []), KeyCombo(keyCode: 53, modifiers: []),
        KeyCombo(keyCode: 0, modifiers: .command), KeyCombo(keyCode: 8, modifiers: .command),
        KeyCombo(keyCode: 13, modifiers: .command), KeyCombo(keyCode: 16, modifiers: .command),
    ]

    static let functionKeys: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
                                            105, 107, 113, 106, 64, 79, 80, 90]

    /// Tên phím theo bố cục ANSI (US). Đủ cho hiển thị; phím lạ hiện mã số.
    public static func keyName(_ code: UInt16) -> String {
        let table: [UInt16: String] = [
            0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H", 34: "I", 38: "J",
            40: "K", 37: "L", 46: "M", 45: "N", 31: "O", 35: "P", 12: "Q", 15: "R", 1: "S", 17: "T",
            32: "U", 9: "V", 13: "W", 7: "X", 16: "Y", 6: "Z",
            29: "0", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9",
            49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            27: "-", 24: "=", 33: "[", 30: "]", 42: "\\", 41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 50: "`",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
            106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        ]
        return table[code] ?? "#\(code)"
    }
}
