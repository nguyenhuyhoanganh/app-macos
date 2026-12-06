import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let manager = ShelfManager.shared
    private let dragMonitor = DragMonitor()
    private var statusItem: NSStatusItem!
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.image
        statusItem.button?.toolTip = "Ledge"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        dragMonitor.onDraggingChanged = { [weak self] dragging in self?.manager.setDragging(dragging) }
        dragMonitor.onShake = { [weak self] point in self?.manager.newShelf(near: point) }
        dragMonitor.wantsTracking = { [weak self] in
            Prefs.isShakeEnabled || (Prefs.showsInstantActions && !(self?.manager.shelves.isEmpty ?? true))
        }
        dragMonitor.start()

        HotKeys.shared.register(.newShelf) { [weak self] in self?.manager.newShelf() }
        HotKeys.shared.register(.clipboardShelf) { [weak self] in self?.manager.newShelfFromClipboard() }
        HotKeys.shared.register(.reopenLast) { [weak self] in self?.manager.reopenLast() }

        Drops.purgeOldFolders()

        // Dùng khi phát triển: `Ledge --demo [file…]` mở sẵn một kệ (có thể kèm file).
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--demo") {
            let paths = args[(i + 1)...].prefix { !$0.hasPrefix("--") }.map { URL(fileURLWithPath: $0) }
            manager.newShelf(urls: paths, near: NSPoint(x: 700, y: 700))
            DevTools.runIfRequested(manager: manager)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        dragMonitor.stop()
    }

    /// Mở app lần nữa (Finder, Spotlight) thì hiện Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }

    // MARK: Menu bar

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(item("New Shelf", .newShelf) { [weak self] in self?.manager.newShelf() })
        menu.addItem(item("New Shelf from Clipboard", .clipboardShelf) { [weak self] in
            self?.manager.newShelfFromClipboard()
        })

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Recent Shelves"))
        if manager.recents.isEmpty {
            let none = NSMenuItem(title: "No recent shelves", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        } else {
            for recent in manager.recents.prefix(6) {
                let entry = ClosureMenuItem(recent.name) { [weak self] in self?.manager.reopen(recent) }
                entry.badge = NSMenuItemBadge(string: recent.paths.count == 1 ? "1 item" : "\(recent.paths.count) items")
                menu.addItem(entry)
            }
        }
        let reopen = item("Reopen Last Shelf", .reopenLast) { [weak self] in self?.manager.reopenLast() }
        reopen.isEnabled = !manager.recents.isEmpty
        menu.addItem(reopen)

        menu.addItem(.separator())
        let closeAll = ClosureMenuItem("Close All Shelves") { [weak self] in self?.manager.closeAll() }
        closeAll.isEnabled = !manager.shelves.isEmpty
        menu.addItem(closeAll)
        menu.addItem(ClosureMenuItem("Settings…", key: ",") { SettingsWindowController.shared.show() })
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Ledge", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ shortcut: HotKeys.Shortcut, _ handler: @escaping () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title, key: shortcut.menuKey, handler: handler)
        item.keyEquivalentModifierMask = shortcut.menuModifiers
        return item
    }
}
