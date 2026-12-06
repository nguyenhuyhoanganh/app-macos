import AppKit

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
    /// Menu chuột phải trên một/các mục đang chọn ở kệ mở rộng.
    static func itemMenu(_ shelf: Shelf, host: (any ShelfHost)?) -> NSMenu {
        let items = shelf.selectedOrAll
        let urls = items.map(\.url)
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Open", symbol: "arrow.up.forward.app") {
            urls.forEach { NSWorkspace.shared.open($0) }
        })
        menu.addItem(ClosureMenuItem("Quick Look", symbol: "eye") { host?.toggleQuickLook() })
        menu.addItem(ClosureMenuItem("Reveal in Finder", symbol: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        })
        menu.addItem(.separator())
        for action in InstantAction.allCases where action != .reveal {
            menu.addItem(ClosureMenuItem(action.title, symbol: action.symbol) {
                action.perform(on: urls, shelf: shelf)
            })
        }
        menu.addItem(ClosureMenuItem("Copy Path", symbol: "link") {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Move to New Shelf", symbol: "rectangle.stack.badge.plus") {
            shelf.remove(ids: Set(items.map(\.id)))
            ShelfManager.shared.newShelf(urls: urls)
        })
        menu.addItem(ClosureMenuItem("Remove from Shelf", symbol: "minus.circle") {
            shelf.remove(ids: Set(items.map(\.id)))
        })
        return menu
    }

    /// Menu chuột phải trên chồng file của kệ thu gọn.
    static func shelfMenu(_ shelf: Shelf, host: (any ShelfHost)?) -> NSMenu {
        let urls = shelf.urls
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Show Files", symbol: "square.grid.2x2") { shelf.expanded = true })
        menu.addItem(ClosureMenuItem("Quick Look", symbol: "eye") { host?.toggleQuickLook() })
        menu.addItem(ClosureMenuItem("Reveal in Finder", symbol: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        })
        menu.addItem(.separator())
        for action in InstantAction.allCases where action != .reveal {
            menu.addItem(ClosureMenuItem(action.title, symbol: action.symbol) {
                action.perform(on: urls, shelf: shelf)
            })
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(shelf.pinned ? "Unpin Shelf" : "Pin Shelf", symbol: "pin") {
            shelf.pinned.toggle()
        })
        menu.addItem(ClosureMenuItem("Clear Shelf", symbol: "trash") {
            shelf.remove(ids: Set(shelf.items.map(\.id)))
        })
        menu.addItem(ClosureMenuItem("Close Shelf", symbol: "xmark") { host?.closeShelf() })
        return menu
    }
}
