import AppKit
import Carbon.HIToolbox

/// Phím tắt toàn cục qua Carbon `RegisterEventHotKey` (không cần quyền Accessibility).
@MainActor
final class HotKeys {
    static let shared = HotKeys()

    struct Shortcut {
        let keyCode: UInt32
        let modifiers: UInt32
        /// Ký tự hiển thị trong menu (NSMenuItem.keyEquivalent).
        let menuKey: String
        let menuModifiers: NSEvent.ModifierFlags

        static let newShelf = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey | shiftKey),
                                       menuKey: " ", menuModifiers: [.option, .shift])
        static let clipboardShelf = Shortcut(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(optionKey | shiftKey),
                                             menuKey: "v", menuModifiers: [.option, .shift])
        static let reopenLast = Shortcut(keyCode: UInt32(kVK_ANSI_Z), modifiers: UInt32(optionKey | shiftKey),
                                         menuKey: "z", menuModifiers: [.option, .shift])
    }

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var installed = false
    private var nextID: UInt32 = 1

    func register(_ shortcut: Shortcut, handler: @escaping () -> Void) {
        installHandlerIfNeeded()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4C44_4745), id: id) // 'LDGE'
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return }
        refs.append(ref)
        handlers[id] = handler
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
