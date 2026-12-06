import AppKit
import LedgeCore
import SwiftUI

/// Ô ghi phím tắt: bấm vào rồi gõ tổ hợp phím; Esc để huỷ, ⌫ để xoá.
struct ShortcutRecorder: View {
    let id: String
    var global = true
    let current: KeyCombo?
    let onChange: (KeyCombo?) -> Void

    @ViewState private var recording = false
    @ViewState private var monitor: Any?
    @ViewState private var message: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 4) {
                Button {
                    recording ? stop() : start()
                } label: {
                    Text(recording ? L("Type shortcut…") : (current?.display ?? L("None")))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(recording ? Color.accentColor : (current == nil ? .secondary : .primary))
                        .frame(minWidth: 96)
                }
                .buttonStyle(.bordered)
                if current != nil && !recording {
                    Button { onChange(nil) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help(L("Clear shortcut"))
                }
            }
            if let message {
                Text(message).font(.caption2).foregroundStyle(.red).multilineTextAlignment(.trailing)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        message = nil
        recording = true
        HotKeys.shared.unregisterAll() // để phím tắt cũ không chạy khi đang ghi
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { NotificationCenter.default.post(name: ShortcutStore.didChange, object: nil) }
        recording = false
    }

    private func handle(_ event: NSEvent) {
        let mods = event.modifierFlags.keyModifiers
        if event.keyCode == 53 && mods.isEmpty { stop(); return }           // Esc
        if (event.keyCode == 51 || event.keyCode == 117) && mods.isEmpty {  // ⌫
            onChange(nil)
            stop()
            return
        }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: mods)
        if global && !combo.isValidGlobal {
            message = L("Use at least one of ⌘ ⌥ ⌃")
            NSSound.beep()
            return
        }
        if !global && mods.isEmpty && !(122...126).contains(event.keyCode) && event.keyCode < 96 {
            message = L("Add a modifier key")
            NSSound.beep()
            return
        }
        if let other = ShortcutStore.conflict(for: combo, exceptID: id) {
            message = LF("Already used by “%@”", other)
            NSSound.beep()
            return
        }
        onChange(combo)
        stop()
    }
}
