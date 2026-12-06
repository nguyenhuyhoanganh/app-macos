import AppKit
import LedgeCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()
    static var isOpen = false

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 580),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = L("Ledge Settings")
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 700, height: 480)
        window.contentViewController = NSHostingController(rootView: SettingsView())
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        Self.isOpen = true
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        Self.isOpen = false
        if !Prefs.isShowingInDock { NSApp.setActivationPolicy(.accessory) }
    }
}

private enum SettingsPane: String, CaseIterable, Identifiable {
    case general, activation, shelf, actions, shortcuts, monitoring, integrations, data
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: L("General")
        case .activation: L("Opening Shelves")
        case .shelf: L("Shelf")
        case .actions: L("Actions")
        case .shortcuts: L("Shortcuts")
        case .monitoring: L("Monitoring")
        case .integrations: L("Integrations")
        case .data: L("Data")
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .activation: "hand.draw"
        case .shelf: "tray.2"
        case .actions: "bolt"
        case .shortcuts: "keyboard"
        case .monitoring: "eye"
        case .integrations: "puzzlepiece.extension"
        case .data: "externaldrive"
        }
    }
}

struct SettingsView: View {
    /// Mục mở sẵn (dùng khi phát triển: `--settings-snapshot out.png <pane>`).
    static var initialPane = "general"
    @ViewState private var pane: SettingsPane? = SettingsPane(rawValue: SettingsView.initialPane) ?? .general

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $pane) { p in
                Label(p.title, systemImage: p.symbol).tag(p)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 200, max: 240)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: GeneralPane()
                case .activation: ActivationPane()
                case .shelf: ShelfPane()
                case .actions: ActionsPane()
                case .shortcuts: ShortcutsPane()
                case .monitoring: MonitoringPane()
                case .integrations: IntegrationsPane()
                case .data: DataPane()
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .navigationTitle((pane ?? .general).title)
        }
        .frame(minWidth: 700, minHeight: 480)
    }
}

// MARK: - Chung

private struct GeneralPane: View {
    @AppStorage(Prefs.showInDock) private var showInDock = false
    @AppStorage(Prefs.restoreShelves) private var restore = true
    @AppStorage(Prefs.language) private var language = AppLanguage.system.rawValue
    @AppStorage(Prefs.outputFolder) private var outputFolder = ""
    @ViewState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @ViewState private var loginError: String?
    @ViewState private var initialLanguage = UserDefaults.standard.string(forKey: Prefs.language) ?? "system"

    var body: some View {
        Form {
            Section {
                Toggle(L("Open at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                Toggle(L("Show Ledge in the Dock"), isOn: $showInDock)
                Toggle(L("Reopen shelves that were open when Ledge quit"), isOn: $restore)
            }
            Section {
                Picker(L("Language"), selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .onChange(of: language) { _, value in Prefs.apply(language: AppLanguage(rawValue: value) ?? .system) }
                if language != initialLanguage {
                    HStack {
                        Text(L("Restart Ledge to use the new language.")).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Restart Ledge")) { Relauncher.relaunch() }
                    }
                }
            }
            Section(L("Files created by actions")) {
                Picker(L("Save to"), selection: $outputFolder) {
                    Text(L("Next to the original")).tag("")
                    if !outputFolder.isEmpty { Text((outputFolder as NSString).abbreviatingWithTildeInPath).tag(outputFolder) }
                }
                Button(L("Choose Folder…")) {
                    if let url = FolderPicker.pick() { outputFolder = url.path }
                }
            }
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = LF("Couldn't change login item: %@", error.localizedDescription)
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

// MARK: - Mở kệ

private struct ActivationPane: View {
    @AppStorage(Prefs.shakeEnabled) private var shake = true
    @AppStorage(Prefs.shakeSensitivity) private var sensitivity = 3
    @AppStorage(Prefs.activationModifier) private var modifier = ActivationModifier.none.rawValue
    @AppStorage(Prefs.notchDrop) private var notch = true
    @AppStorage(Prefs.notchOnAllScreens) private var notchEverywhere = false
    @ViewState private var ignored: [String] = Prefs.ignoredBundleIDs

    var body: some View {
        Form {
            Section(L("While dragging files")) {
                Toggle(L("Shake the cursor to open a shelf"), isOn: $shake)
                LabeledContent(L("Shake sensitivity")) {
                    HStack {
                        Text(L("Low")).font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { Double(sensitivity) }, set: { sensitivity = Int($0.rounded()) }),
                               in: 1...5, step: 1)
                            .frame(width: 160)
                        Text(L("High")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(!shake)
                Picker(L("Hold a key to open a shelf"), selection: $modifier) {
                    ForEach(ActivationModifier.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle(L("Drop files on the notch to open a shelf"), isOn: $notch)
                Toggle(L("Show a drop zone at the top of screens without a notch"), isOn: $notchEverywhere)
                    .disabled(!notch)
            }
            Section {
                if ignored.isEmpty {
                    Text(L("No apps ignored")).foregroundStyle(.secondary)
                }
                ForEach(ignored, id: \.self) { id in
                    HStack {
                        AppLabel(bundleID: id)
                        Spacer()
                        Button(role: .destructive) { save(ignored.filter { $0 != id }) } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Button(L("Add App…")) {
                    let panel = NSOpenPanel()
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    panel.allowedContentTypes = [.application]
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK {
                        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
                        save(Array(Set(ignored + ids)).sorted())
                    }
                }
            } header: {
                Text(L("Ignored apps"))
            } footer: {
                Text(L("Dragging from these apps never opens a shelf, e.g. design tools where you shake things on purpose."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func save(_ ids: [String]) {
        ignored = ids
        UserDefaults.standard.set(ids, forKey: Prefs.ignoredApps)
    }
}

private struct AppLabel: View {
    let bundleID: String
    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                Text(FileManager.default.displayName(atPath: url.path))
            } else {
                Text(bundleID)
            }
        }
    }
}

// MARK: - Kệ

private struct ShelfPane: View {
    @AppStorage(Prefs.placement) private var placement = ShelfPlacement.Mode.nearCursor.rawValue
    @AppStorage(Prefs.snapping) private var snapping = true
    @AppStorage(Prefs.retractAfterFirstDrop) private var retract = false
    @AppStorage(Prefs.currentSpaceOnly) private var currentSpace = false
    @AppStorage(Prefs.colorShelves) private var colors = false
    @AppStorage(Prefs.closeWhenEmptied) private var closeWhenEmptied = true
    @AppStorage(Prefs.closeAfterAnyDragOut) private var closeAfterAny = false
    @AppStorage(Prefs.alwaysCopyOut) private var alwaysCopy = false

    var body: some View {
        Form {
            Section(L("Position")) {
                Picker(L("New shelf appears"), selection: $placement) {
                    Text(L("Near cursor")).tag(ShelfPlacement.Mode.nearCursor.rawValue)
                    Text(L("Right edge")).tag(ShelfPlacement.Mode.rightEdge.rawValue)
                }
                .pickerStyle(.segmented)
                Toggle(L("Snap to screen edges and other shelves"), isOn: $snapping)
                Text(L("A shelf dropped at a screen edge docks there and slides away until you hover or drag files to it. Hold ⌘ while moving to place it freely."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("Move a new shelf aside after the first drop"), isOn: $retract)
                Toggle(L("Show shelves only in the current Space"), isOn: $currentSpace)
                Toggle(L("Give each new shelf its own color"), isOn: $colors)
            }
            Section(L("Dragging out")) {
                Toggle(L("Close a shelf when all items are moved out"), isOn: $closeWhenEmptied)
                Toggle(L("Close a shelf after any drag out"), isOn: $closeAfterAny)
                Toggle(L("Always copy items when dragging out"), isOn: $alwaysCopy)
                Text(L("By default macOS moves files dragged to the same disk and copies them to another disk. Pinned shelves never close on their own."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Hành động

private struct ActionsPane: View {
    @AppStorage(Prefs.showInstantActions) private var showActions = true
    @ViewState private var instant: [String] = Prefs.instantActions
    @ViewState private var shortcuts: [String: KeyCombo] = ShortcutStore.shelfShortcuts

    var body: some View {
        Form {
            Section {
                Toggle(L("Show Instant Actions under a shelf while dragging"), isOn: $showActions)
                Text(LF("Pick up to %d actions to show as tiles. Hold ⌥ on a shelf to repeat recent actions.", 5))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(ActionGroup.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(Actions.all.filter { $0.group == group }) { action in
                        HStack(spacing: 10) {
                            Toggle(isOn: Binding(get: { instant.contains(action.id) }, set: { on in toggle(action.id, on) })) {
                                Label(action.title, systemImage: action.symbol)
                            }
                            .disabled(!instant.contains(action.id) && instant.count >= 5)
                            Spacer()
                            ShortcutRecorder(id: action.id, global: false, current: shortcuts[action.id]) { combo in
                                ShortcutStore.setShelf(combo, for: action.id)
                                shortcuts = ShortcutStore.shelfShortcuts
                            }
                        }
                    }
                }
            }
        }
    }

    private func toggle(_ id: String, _ on: Bool) {
        if on { instant.append(id) } else { instant.removeAll { $0 == id } }
        let order = Actions.all.map(\.id)
        instant.sort { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
        UserDefaults.standard.set(instant, forKey: Prefs.instantActionIDs)
    }
}

// MARK: - Phím tắt

private struct ShortcutsPane: View {
    @ViewState private var version = 0

    var body: some View {
        Form {
            Section(L("Global shortcuts")) {
                ForEach(GlobalShortcut.allCases) { s in
                    LabeledContent(s.title) {
                        ShortcutRecorder(id: s.rawValue, current: ShortcutStore.combo(for: s)) { combo in
                            ShortcutStore.set(combo, for: s)
                            version += 1
                        }
                        .id("\(s.rawValue)-\(version)")
                    }
                }
            }
            Section(L("On a shelf")) {
                ForEach([("Space", L("Quick Look")), ("⌫", L("Remove selected items")), ("⌘A", L("Select all")),
                         ("⌘C", L("Copy")), ("⌘W", L("Close shelf")), ("Esc", L("Collapse")),
                         ("⌥", L("Show recent actions")), ("⇧ / ⌘ click", L("Select a range / toggle items"))], id: \.0) { key, what in
                    LabeledContent(what) { KeyCap(key) }
                }
                Text(L("Shortcuts for actions are set in the Actions pane. They work while a shelf is selected."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct KeyCap: View {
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

// MARK: - Theo dõi

private struct MonitoringPane: View {
    @AppStorage(Prefs.screenshotMonitoring) private var screenshots = false
    @AppStorage(Prefs.screenshotSameShelf) private var sameShelf = true
    @AppStorage(Prefs.screenshotCopyToClipboard) private var copyShot = false
    @ViewState private var rules: [FolderRule] = Monitors.shared.rules

    var body: some View {
        Form {
            Section {
                Toggle(L("Show new screenshots on a shelf"), isOn: $screenshots)
                    .onChange(of: screenshots) { _, _ in Monitors.shared.reload() }
                LabeledContent(L("Screenshots folder"),
                               value: (Monitors.screenshotFolder.path as NSString).abbreviatingWithTildeInPath)
                Picker(L("Show screenshots in"), selection: $sameShelf) {
                    Text(L("One screenshot shelf")).tag(true)
                    Text(L("A new shelf each time")).tag(false)
                }
                Toggle(L("Also copy each screenshot to the clipboard"), isOn: $copyShot)
            } header: {
                Text(L("Screenshots"))
            } footer: {
                Text(L("Tip: turn off “Show Floating Thumbnail” in the Screenshot app (⇧⌘5 › Options) so screenshots reach Ledge right away."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                if rules.isEmpty { Text(L("No folders monitored")).foregroundStyle(.secondary) }
                ForEach($rules) { $rule in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Toggle("", isOn: $rule.enabled).labelsHidden()
                            Image(systemName: "folder")
                            Text((rule.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button(role: .destructive) { rules.removeAll { $0.id == rule.id } } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                        }
                        HStack(spacing: 12) {
                            Toggle(L("Include subfolders"), isOn: $rule.includeSubfolders)
                            Picker("", selection: $rule.target) {
                                Text(L("Same shelf")).tag(FolderRule.Target.sameShelf)
                                Text(L("New shelf per file")).tag(FolderRule.Target.newShelfEach)
                            }
                            .labelsHidden()
                            .fixedSize()
                            TextField(L("Only these extensions, e.g. pdf, png"), text: Binding(
                                get: { rule.extensions.joined(separator: ", ") },
                                set: { rule.extensions = FolderRule.parseExtensions($0) }))
                                .textFieldStyle(.roundedBorder)
                        }
                        .font(.callout)
                    }
                    .padding(.vertical, 2)
                }
                Button(L("Add Folder…")) {
                    if let url = FolderPicker.pick() { rules.append(FolderRule(path: url.path)) }
                }
            } header: {
                Text(L("Folders"))
            } footer: {
                Text(L("New files that appear in these folders (downloads, exports…) are put on a shelf. Uses macOS file events, so idle folders cost nothing."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onChange(of: rules) { _, value in Monitors.shared.rules = value }
    }
}

// MARK: - Tích hợp

private struct IntegrationsPane: View {
    var body: some View {
        Form {
            Section {
                ForEach([("ledge://new", L("New empty shelf")), ("ledge://clipboard", L("Shelf from clipboard")),
                         ("ledge://add?path=/path/to/file", L("Add files (repeat path=…)")),
                         ("ledge://add?last=1&path=…", L("Add to the last shelf")),
                         ("ledge://reopen", L("Reopen last shelf")), ("ledge://capture?mode=area", L("Screenshot to shelf"))],
                        id: \.0) { url, what in
                    LabeledContent(what) {
                        HStack {
                            Text(url).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            Button { copy(url) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text(L("URL scheme"))
            } footer: {
                Text(L("Use these in the Shortcuts app with the “Open URLs” action, or from Terminal with `open`."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("System")) {
                LabeledContent(L("Services menu")) {
                    Text(L("Right-click files or text › Services › Add to Ledge")).foregroundStyle(.secondary)
                }
                LabeledContent(L("Share menu")) {
                    Button(L("Open Extensions Settings")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences")!)
                    }
                }
                LabeledContent(L("Widgets")) {
                    Text(L("Edit Widgets on the desktop › Ledge › Recent Shelves")).foregroundStyle(.secondary)
                }
            }
            Section(L("Launchers")) {
                LabeledContent("Alfred") {
                    Button(L("Install Workflow")) { Integrations.installAlfred() }
                }
                LabeledContent("Raycast") {
                    Button(L("Show Script Commands")) { Integrations.revealRaycast() }
                }
                Text(L("In Raycast: Settings › Extensions › Script Commands › Add Directories, then pick the folder that opens."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

// MARK: - Dữ liệu

private struct DataPane: View {
    @ViewState private var tempSize: Int64?
    @ViewState private var recentCount = ShelfManager.shared.recents.count
    @ViewState private var confirmClear = false
    @ViewState private var confirmReset = false

    var body: some View {
        Form {
            Section {
                LabeledContent(L("Temporary files"),
                               value: tempSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "…")
                HStack {
                    Button(L("Show in Finder")) {
                        try? FileManager.default.createDirectory(at: Drops.baseFolder, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([Drops.baseFolder])
                    }
                    Button(L("Clear Temporary Files…"), role: .destructive) { confirmClear = true }
                }
            } header: {
                Text(L("Temporary files"))
            } footer: {
                Text(L("Images, text and links dropped from apps are saved here so they can sit on a shelf. Files older than 7 days are removed automatically."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Recent shelves")) {
                LabeledContent(L("Saved"), value: "\(recentCount)")
                Button(L("Clear Recent Shelves")) {
                    ShelfManager.shared.clearRecents()
                    recentCount = 0
                }
            }
            Section {
                Button(L("Restore Default Settings…"), role: .destructive) { confirmReset = true }
            }
        }
        .task { tempSize = await Task.detached { DataUsage.size(of: Drops.baseFolder) }.value }
        .confirmationDialog(L("Delete all temporary files?"), isPresented: $confirmClear) {
            Button(L("Delete"), role: .destructive) {
                try? FileManager.default.removeItem(at: Drops.baseFolder)
                ShelfManager.shared.shelves.forEach { $0.removeMissing() }
                tempSize = 0
            }
        } message: {
            Text(L("Items on shelves that come from these files will disappear. This can't be undone."))
        }
        .confirmationDialog(L("Restore default settings?"), isPresented: $confirmReset) {
            Button(L("Restore Defaults"), role: .destructive) {
                Prefs.resetAll()
                Prefs.register()
                NotificationCenter.default.post(name: ShortcutStore.didChange, object: nil)
                Monitors.shared.reload()
            }
        } message: {
            Text(L("Recent shelves and monitored folders are kept."))
        }
    }
}

enum DataUsage {
    static func size(of folder: URL) -> Int64 {
        guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in e {
            total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }
}

@MainActor
enum FolderPicker {
    static func pick() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}

@MainActor
enum Relauncher {
    static func relaunch() {
        ShelfManager.shared.saveOpenShelves()
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}

/// Alfred workflow và Raycast script commands đi kèm trong app (Resources/Integrations).
@MainActor
enum Integrations {
    static var resources: URL? { Bundle.main.resourceURL?.appendingPathComponent("Integrations") }

    static func installAlfred() {
        guard let wf = resources?.appendingPathComponent("Ledge.alfredworkflow"),
              FileManager.default.fileExists(atPath: wf.path) else { NSSound.beep(); return }
        NSWorkspace.shared.open(wf)
    }

    /// Chép script Raycast ra Application Support (đường dẫn cố định, không đổi theo bản cài).
    static func revealRaycast() {
        guard let src = resources?.appendingPathComponent("Raycast") else { NSSound.beep(); return }
        let dest = ShelfManager.supportFolder.appendingPathComponent("Raycast")
        try? FileManager.default.createDirectory(at: ShelfManager.supportFolder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.copyItem(at: src, to: dest)
        NSWorkspace.shared.activateFileViewerSelecting([dest])
    }
}
