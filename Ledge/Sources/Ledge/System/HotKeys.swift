import AppKit
import Carbon.HIToolbox
import LedgeCore

/// Phím tắt toàn cục qua Carbon `RegisterEventHotKey` (không cần quyền Accessibility).
@MainActor
final class HotKeys {
    static let shared = HotKeys()

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var installed = false
    private var nextID: UInt32 = 1

    func register(_ combo: KeyCombo, handler: @escaping () -> Void) {
        installHandlerIfNeeded()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4C44_4745), id: id) // 'LDGE'
        let status = RegisterEventHotKey(UInt32(combo.keyCode), combo.modifiers.carbon, hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return }
        refs.append(ref)
        handlers[id] = handler
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        handlers = [:]
    }

    fileprivate func fire(_ id: UInt32) { handlers[id]?() }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            if status == noErr {
                let id = hotKeyID.id
                MainActor.assumeIsolated { HotKeys.shared.fire(id) }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

/// Các phím tắt toàn cục người dùng gán được.
enum GlobalShortcut: String, CaseIterable, Identifiable {
    case newShelf, clipboardShelf, reopenLast, addClipboardToLast, captureArea, captureWindow, captureScreen, closeAll
    var id: String { rawValue }

    var title: String {
        switch self {
        case .newShelf: L("New shelf")
        case .clipboardShelf: L("New shelf from clipboard")
        case .reopenLast: L("Reopen last shelf")
        case .addClipboardToLast: L("Add clipboard to last shelf")
        case .captureArea: L("Capture area")
        case .captureWindow: L("Capture window")
        case .captureScreen: L("Capture entire screen")
        case .closeAll: L("Close all shelves")
        }
    }

    var defaultCombo: KeyCombo? {
        let optShift: KeyModifiers = [.option, .shift]
        switch self {
        case .newShelf: return KeyCombo(keyCode: 49, modifiers: optShift)       // ⌥⇧Space
        case .clipboardShelf: return KeyCombo(keyCode: 9, modifiers: optShift)  // ⌥⇧V
        case .reopenLast: return KeyCombo(keyCode: 6, modifiers: optShift)      // ⌥⇧Z
        default: return nil
        }
    }
}

/// Lưu phím tắt: toàn cục theo `GlobalShortcut`, trong kệ theo id hành động.
@MainActor
enum ShortcutStore {
    static let didChange = Notification.Name("LedgeShortcutsDidChange")
    /// Đánh dấu "đã xoá phím tắt" (khác với "chưa đổi → dùng mặc định").
    private static let cleared = KeyCombo(keyCode: .max, modifiers: [])

    static func combo(for shortcut: GlobalShortcut) -> KeyCombo? {
        let stored: [String: KeyCombo] = Prefs.decode([String: KeyCombo].self, Prefs.globalShortcuts) ?? [:]
        guard let value = stored[shortcut.rawValue] else { return shortcut.defaultCombo }
        return value == cleared ? nil : value
    }

    static func set(_ combo: KeyCombo?, for shortcut: GlobalShortcut) {
        var stored: [String: KeyCombo] = Prefs.decode([String: KeyCombo].self, Prefs.globalShortcuts) ?? [:]
        stored[shortcut.rawValue] = combo ?? cleared
        Prefs.encode(stored, Prefs.globalShortcuts)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static var shelfShortcuts: [String: KeyCombo] {
        Prefs.decode([String: KeyCombo].self, Prefs.shelfShortcuts) ?? [:]
    }

    static func setShelf(_ combo: KeyCombo?, for actionID: String) {
        var stored = shelfShortcuts
        stored[actionID] = combo
        Prefs.encode(stored, Prefs.shelfShortcuts)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// Tên chỗ đang dùng tổ hợp này (để báo trùng), trừ chính `exceptID`.
    static func conflict(for combo: KeyCombo, exceptID: String) -> String? {
        for s in GlobalShortcut.allCases where s.rawValue != exceptID && Self.combo(for: s) == combo { return s.title }
        for (id, c) in shelfShortcuts where id != exceptID && c == combo { return Actions.action(id)?.title }
        if KeyCombo.reservedInShelf.contains(combo) && Actions.action(exceptID) != nil { return L("a built-in shelf key") }
        return nil
    }

    /// Gán tổ hợp phím làm keyEquivalent của menu (chỉ để hiển thị).
    static func apply(_ combo: KeyCombo, to item: NSMenuItem) {
        let name = KeyCombo.keyName(combo.keyCode)
        let special: [UInt16: String] = [49: " ", 36: "\r", 48: "\t", 51: "\u{8}", 53: "\u{1b}",
                                         123: "\u{F702}", 124: "\u{F703}", 125: "\u{F701}", 126: "\u{F700}"]
        item.keyEquivalent = special[combo.keyCode] ?? (name.count == 1 ? name.lowercased() : "")
        var mask: NSEvent.ModifierFlags = []
        if combo.modifiers.contains(.command) { mask.insert(.command) }
        if combo.modifiers.contains(.option) { mask.insert(.option) }
        if combo.modifiers.contains(.control) { mask.insert(.control) }
        if combo.modifiers.contains(.shift) { mask.insert(.shift) }
        item.keyEquivalentModifierMask = mask
    }
}
