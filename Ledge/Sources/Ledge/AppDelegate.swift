import AppKit
import LedgeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let manager = ShelfManager.shared
    private let dragMonitor = DragMonitor()
    private let services = ServiceProvider()
    private var statusItem: NSStatusItem!
    private var observers: [NSObjectProtocol] = []
    private var lastDockPref: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()
        applyDockIcon()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.image
        statusItem.button?.toolTip = "Ledge"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        dragMonitor.onDraggingChanged = { [weak self] dragging in
            self?.manager.setDragging(dragging)
            NotchZone.shared.setDragging(dragging)
        }
        dragMonitor.onTrigger = { [weak self] point in self?.manager.newShelf(near: point) }
        dragMonitor.wantsTracking = { [weak self] in
            Prefs.isShakeEnabled || Prefs.modifier != .none || Prefs.isNotchDropEnabled
                || (Prefs.showsInstantActions && !(self?.manager.shelves.isEmpty ?? true))
        }
        dragMonitor.start()

        registerHotKeys()
        NSApp.servicesProvider = services

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ShortcutStore.didChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.registerHotKeys() }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                self.applyDockIcon()
                self.manager.applyPrefs()
            }
        })

        Monitors.shared.reload()
        Drops.purgeOldFolders()
        if !CommandLine.arguments.contains(where: { $0.hasPrefix("--") }) { manager.restoreShelves() }

        if DevTools.runCommandLine(manager: manager) { return }

        // Dùng khi phát triển: `Ledge --demo [file…]` mở sẵn một kệ (có thể kèm file).
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--demo") {
            let paths = args[(i + 1)...].prefix { !$0.hasPrefix("--") }.map { URL(fileURLWithPath: $0) }
            manager.newShelf(urls: paths, near: NSPoint(x: 700, y: 700))
            DevTools.runIfRequested(manager: manager)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        manager.saveOpenShelves()
        dragMonitor.stop()
    }

    /// Mở app lần nữa (Finder, Spotlight, Dock) thì hiện Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }

    /// URL scheme `ledge://…`
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if let command = LedgeCommand(url: url) { manager.handle(command) }
        }
    }

    /// Thả file lên icon Ledge ở Dock hoặc mở file bằng Ledge.
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        manager.newShelf(urls: filenames.map { URL(fileURLWithPath: $0) })
        sender.reply(toOpenOrPrint: .success)
    }

    private func applyDockIcon() {
        let show = Prefs.isShowingInDock || SettingsWindowController.isOpen
        guard show != lastDockPref else { return }
        lastDockPref = show
        NSApp.setActivationPolicy(show ? .regular : .accessory)
    }

    func registerHotKeys() {
        HotKeys.shared.unregisterAll()
        for shortcut in GlobalShortcut.allCases {
            guard let combo = ShortcutStore.combo(for: shortcut) else { continue }
            HotKeys.shared.register(combo) { [weak self] in self?.perform(shortcut) }
        }
    }

    private func perform(_ shortcut: GlobalShortcut) {
        switch shortcut {
        case .newShelf: manager.newShelf()
        case .clipboardShelf: manager.newShelfFromClipboard()
        case .reopenLast: manager.reopenLast()
        case .addClipboardToLast: manager.addClipboardToLastShelf()
        case .captureArea: Capture.run(.area)
        case .captureWindow: Capture.run(.window)
        case .captureScreen: Capture.run(.screen)
        case .closeAll: manager.closeAll()
        }
    }

    // MARK: Menu bar

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(item(L("New Shelf"), .newShelf, symbol: "plus.rectangle.on.rectangle"))
        menu.addItem(item(L("New Shelf from Clipboard"), .clipboardShelf, symbol: "doc.on.clipboard"))
        let addLast = item(L("Add Clipboard to Last Shelf"), .addClipboardToLast, symbol: "tray.and.arrow.down")
        addLast.isEnabled = !manager.shelves.isEmpty
        menu.addItem(addLast)

        let capture = NSMenuItem(title: L("Take Screenshot"), action: nil, keyEquivalent: "")
        capture.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil)
        let captureMenu = NSMenu()
        captureMenu.addItem(item(L("Capture Area…"), .captureArea))
        captureMenu.addItem(item(L("Capture Window…"), .captureWindow))
        captureMenu.addItem(item(L("Capture Entire Screen"), .captureScreen))
        capture.submenu = captureMenu
        menu.addItem(capture)

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: L("Recent Shelves")))
        if manager.recents.isEmpty {
            let none = NSMenuItem(title: L("No recent shelves"), action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        } else {
            for recent in manager.recents.prefix(6) {
                let entry = ClosureMenuItem(recent.name) { [weak self] in self?.manager.reopen(recent) }
                entry.badge = NSMenuItemBadge(string: itemsLabel(recent.paths.count))
                menu.addItem(entry)
            }
        }
        let reopen = item(L("Reopen Last Shelf"), .reopenLast)
        reopen.isEnabled = !manager.recents.isEmpty
        menu.addItem(reopen)

        menu.addItem(.separator())
        let closeAll = item(L("Close All Shelves"), .closeAll)
        closeAll.isEnabled = !manager.shelves.isEmpty
        menu.addItem(closeAll)
        menu.addItem(ClosureMenuItem(L("Settings…"), key: ",") { SettingsWindowController.shared.show() })
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L("Quit Ledge"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ shortcut: GlobalShortcut, symbol: String? = nil) -> NSMenuItem {
        let item = ClosureMenuItem(title, symbol: symbol) { [weak self] in self?.perform(shortcut) }
        if let combo = ShortcutStore.combo(for: shortcut) { ShortcutStore.apply(combo, to: item) }
        return item
    }
}
