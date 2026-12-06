import AppKit
import LedgeCore

/// NSMenuItem chạy một closure (khỏi cần target/selector riêng cho từng mục).
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, symbol: String? = nil, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }
}

@MainActor
enum ShelfMenus {
    /// Menu chuột phải trên một/các mục (kệ mở rộng) hoặc trên chồng file (kệ thu gọn).
    static func itemMenu(_ shelf: Shelf, items: [ShelfItem], host: (any ShelfHost)?, wholeShelf: Bool) -> NSMenu {
        let urls = items.map(\.url)
        let menu = NSMenu()
        if wholeShelf {
            menu.addItem(ClosureMenuItem(L("Show Files"), symbol: "square.grid.2x2") { shelf.expanded = true })
        } else {
            menu.addItem(ClosureMenuItem(L("Open"), symbol: "arrow.up.forward.app") {
                urls.forEach { NSWorkspace.shared.open($0) }
            })
        }
        let openWith = NSMenuItem(title: L("Open With"), action: nil, keyEquivalent: "")
        openWith.image = NSImage(systemSymbolName: "arrow.up.right.square", accessibilityDescription: nil)
        openWith.submenu = OpenWith.menu(for: urls)
        menu.addItem(openWith)
        menu.addItem(ClosureMenuItem(L("Quick Look"), symbol: "eye") { host?.toggleQuickLook() })
        menu.addItem(.separator())

        // Hành động theo nhóm; nhóm chỉ có một mục dùng được thì đặt thẳng, nhiều thì thành menu con.
        let shortcuts = ShortcutStore.shelfShortcuts
        for group in ActionGroup.allCases {
            let available = Actions.all.filter { $0.group == group && $0.isAvailable(for: items) }
            guard !available.isEmpty else { continue }
            let entries = available.map { action -> NSMenuItem in
                let item = ClosureMenuItem(action.title, symbol: action.symbol) {
                    Actions.run(action, on: items, shelf: shelf)
                }
                if let combo = shortcuts[action.id] { ShortcutStore.apply(combo, to: item) }
                return item
            }
            if group == .share || group == .file {
                entries.forEach(menu.addItem)
            } else {
                let sub = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
                sub.image = NSImage(systemSymbolName: group == .image ? "photo" : "doc.richtext",
                                    accessibilityDescription: nil)
                sub.submenu = NSMenu()
                entries.forEach { sub.submenu?.addItem($0) }
                menu.addItem(sub)
            }
            menu.addItem(.separator())
        }

        if !wholeShelf {
            menu.addItem(ClosureMenuItem(L("Move to New Shelf"), symbol: "rectangle.stack.badge.plus") {
                shelf.remove(ids: Set(items.map(\.id)))
                ShelfManager.shared.newShelf(urls: urls)
            })
            menu.addItem(ClosureMenuItem(L("Remove from Shelf"), symbol: "minus.circle") {
                shelf.remove(ids: Set(items.map(\.id)))
            })
        } else {
            addShelfItems(to: menu, shelf: shelf, host: host)
        }
        return menu
    }

    /// Các mục về chính kệ: ghim, màu, gắn mép, xoá sạch, đóng.
    static func addShelfItems(to menu: NSMenu, shelf: Shelf, host: (any ShelfHost)?) {
        menu.addItem(ClosureMenuItem(shelf.pinned ? L("Unpin Shelf") : L("Pin Shelf"), symbol: "pin") {
            shelf.pinned.toggle()
        })
        let colorItem = NSMenuItem(title: L("Color"), action: nil, keyEquivalent: "")
        colorItem.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
        let colors = NSMenu()
        colors.addItem(ClosureMenuItem(L("None")) { shelf.color = nil })
        for c in ShelfColor.allCases {
            let item = ClosureMenuItem(c.title) { shelf.color = c }
            item.image = swatch(NSColor(c.color))
            item.state = shelf.color == c ? .on : .off
            colors.addItem(item)
        }
        colorItem.submenu = colors
        menu.addItem(colorItem)
        if shelf.dockEdge == nil {
            menu.addItem(ClosureMenuItem(L("Dock to Left Edge"), symbol: "sidebar.left") { host?.dock(.left) })
            menu.addItem(ClosureMenuItem(L("Dock to Right Edge"), symbol: "sidebar.right") { host?.dock(.right) })
        } else {
            menu.addItem(ClosureMenuItem(L("Undock"), symbol: "macwindow") { host?.dock(nil) })
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(L("Clear Shelf"), symbol: "trash.slash") {
            shelf.remove(ids: Set(shelf.items.map(\.id)))
        })
        menu.addItem(ClosureMenuItem(L("Close Shelf"), symbol: "xmark") { host?.closeShelf() })
    }

    private static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }
}
