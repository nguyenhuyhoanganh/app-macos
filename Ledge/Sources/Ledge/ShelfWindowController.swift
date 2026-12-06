import AppKit
import Quartz
import SwiftUI

/// Cửa sổ kệ: panel trong suốt, không viền, nổi trên mọi cửa sổ và mọi Space,
/// không cướp focus của app đang dùng khi xuất hiện.
final class ShelfPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?
    weak var previewController: ShelfWindowController?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 260, height: 260),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) != true { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) {
        // Esc
        _ = keyHandler?(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: windowNumber, context: nil, characters: "\u{1b}",
                                         charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
    }

    // MARK: Quick Look (QLPreviewPanel tìm controller trong responder chain của cửa sổ key)

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { previewController != nil }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = previewController
        panel.delegate = previewController
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }
}

/// NSHostingView nhận luôn cú click đầu tiên khi panel chưa phải cửa sổ key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class ShelfWindowController: NSObject, ShelfHost, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    let shelf: Shelf
    let panel = ShelfPanel()
    private unowned let manager: ShelfManager
    private var previewURLs: [URL] = []

    init(shelf: Shelf, manager: ShelfManager) {
        self.shelf = shelf
        self.manager = manager
        super.init()
        let hosting = FirstMouseHostingView(rootView: ShelfView(shelf: shelf, manager: manager, host: nil))
        hosting.rootView = ShelfView(shelf: shelf, manager: manager, host: self)
        // Đo kích thước tự nhiên khi hosting view còn tự co giãn, rồi tắt đi:
        // từ đó cửa sổ đổi cỡ qua `resize(to:)` (giữ mép trên cố định).
        let natural = hosting.fittingSize
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        initialSize = natural.width > 1 ? natural : CGSize(width: 258, height: 290)
        panel.setContentSize(initialSize)
        panel.previewController = self
        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
    }

    /// Kích thước tự nhiên của nội dung lúc tạo (dùng để đặt vị trí trước khi hiện).
    private var initialSize = CGSize(width: 258, height: 290)
    var fittingSize: CGSize { initialSize }

    func show(at frame: NSRect) {
        panel.setFrame(frame, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }
    }

    // MARK: ShelfHost

    /// Giữ nguyên mép trên-trái khi nội dung đổi kích thước (mở rộng, hiện Instant Actions…).
    func resize(to size: CGSize) {
        let old = panel.frame
        guard abs(old.width - size.width) > 0.5 || abs(old.height - size.height) > 0.5 else { return }
        var frame = NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        if let visible = panel.screen?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX - 20), visible.maxX - frame.width + 20)
            frame.origin.y = max(frame.minY, visible.minY - 20)
        }
        panel.setFrame(frame, display: true)
    }

    func closeShelf() { manager.close(shelf) }

    func dragEnded(urls: [URL], operation: NSDragOperation) {
        manager.dragEnded(from: shelf)
    }

    func toggleQuickLook() {
        let ql = QLPreviewPanel.shared()!
        if QLPreviewPanel.sharedPreviewPanelExists(), ql.isVisible {
            ql.orderOut(nil)
            return
        }
        previewURLs = shelf.selectedOrAll.map(\.url)
        guard !previewURLs.isEmpty else { return }
        NSApp.activate()
        panel.makeKey()
        ql.updateController()
        ql.reloadData()
        ql.makeKeyAndOrderFront(nil)
    }

    // MARK: Bàn phím (khi kệ là cửa sổ key)

    private func handleKey(_ event: NSEvent) -> Bool {
        let cmd = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 49: // Space
            toggleQuickLook()
        case 51, 117: // Delete, Forward Delete
            let ids = shelf.selection.isEmpty ? [] : shelf.selection
            shelf.remove(ids: ids)
        case 53: // Esc
            if shelf.expanded { shelf.expanded = false } else { panel.resignKey() }
        case 0 where cmd: // ⌘A
            shelf.selection = Set(shelf.items.map(\.id))
        case 8 where cmd: // ⌘C
            InstantAction.copy.perform(on: shelf.selectedOrAll.map(\.url), shelf: shelf)
        case 13 where cmd: // ⌘W
            closeShelf()
        case 16 where cmd: // ⌘Y
            toggleQuickLook()
        default:
            return false
        }
        return true
    }

    // MARK: QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { previewURLs.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { previewURLs[index] as NSURL }
    }
}
