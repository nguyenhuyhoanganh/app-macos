import AppKit
import LedgeCore
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Ledge Settings"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView())
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

struct SettingsView: View {
    @AppStorage(Prefs.shakeEnabled) private var shakeEnabled = true
    @AppStorage(Prefs.shakeSensitivity) private var sensitivity = 3
    @AppStorage(Prefs.closeWhenEmptied) private var closeWhenEmptied = true
    @AppStorage(Prefs.showInstantActions) private var showActions = true
    @AppStorage(Prefs.placement) private var placement = ShelfPlacement.Mode.nearCursor.rawValue
    @ViewState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @ViewState private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }

            Section("Opening a shelf") {
                Toggle("Shake the cursor while dragging to open a shelf", isOn: $shakeEnabled)
                LabeledContent("Shake sensitivity") {
                    HStack {
                        Text("Low").font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { Double(sensitivity) }, set: { sensitivity = Int($0.rounded()) }),
                               in: 1...5, step: 1)
                            .frame(width: 160)
                        Text("High").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(!shakeEnabled)
                Picker("New shelf appears", selection: $placement) {
                    Text("Near cursor").tag(ShelfPlacement.Mode.nearCursor.rawValue)
                    Text("Right edge").tag(ShelfPlacement.Mode.rightEdge.rawValue)
                }
                .pickerStyle(.segmented)
            }

            Section("Shelf") {
                Toggle("Close shelf when all items are moved out", isOn: $closeWhenEmptied)
                Toggle("Show Instant Actions while dragging", isOn: $showActions)
            }

            Section("Keyboard shortcuts") {
                LabeledContent("New shelf") { KeyCap("⌥ ⇧ Space") }
                LabeledContent("New shelf from clipboard") { KeyCap("⌥ ⇧ V") }
                LabeledContent("Reopen last shelf") { KeyCap("⌥ ⇧ Z") }
                LabeledContent("On a shelf") {
                    Text("Space Quick Look · ⌫ Remove · ⌘A Select all · Esc Collapse")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Text("Ledge lives in the menu bar. Shelves hold references to your files; nothing is copied until you drop it somewhere. Dragging a file out to the same disk moves it, and it leaves the shelf.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(width: 560, height: 520)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change login item: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct KeyCap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.quaternary, in: .rect(cornerRadius: 7))
    }
}
