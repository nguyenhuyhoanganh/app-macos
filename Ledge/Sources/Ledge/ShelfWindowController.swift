import AppKit
import Combine
import LedgeCore
import Quartz
import SwiftUI

/// Cửa sổ kệ: panel trong suốt, không viền, nổi trên mọi cửa sổ, không cướp focus khi xuất hiện.
final class ShelfPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?
    var flagsHandler: ((NSEvent.ModifierFlags) -> Void)?
    weak var previewController: ShelfWindowController?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 260, height: 260),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .utilityWindow
        applySpaceBehavior()
    }

    func applySpaceBehavior() {
        collectionBehavior = Prefs.isCurrentSpaceOnly
            ? [.fullScreenAuxiliary, .ignoresCycle]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Kệ gắn mép được phép nằm một phần ngoài màn hình (chỉ ló một dải).
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) != true { super.keyDown(with: event) }
    }

    override func flagsChanged(with event: NSEvent) {
        flagsHandler?(event.modifierFlags)
        super.flagsChanged(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: windowNumber, context: nil, characters: "\u{1b}",
                                      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
            _ = keyHandler?(esc)
        }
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

/// NSHostingView nhận cú click đầu tiên khi panel chưa là cửa sổ key, và báo chuột vào/ra.
final class ShelfHostingView<Content: View>: NSHostingView<Content> {
    var onHover: ((Bool) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds.insetBy(dx: ShelfSnapping.inset, dy: ShelfSnapping.inset),
                                       options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

@MainActor
final class ShelfWindowController: NSObject, ShelfHost, NSWindowDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    let shelf: Shelf
    let panel = ShelfPanel()
    private unowned let manager: ShelfManager
    private var previewURLs: [URL] = []
    private var initialSize = CGSize(width: 258, height: 290)
    /// Đang đặt khung bằng code (không coi là người dùng kéo kệ).
    private var programmatic = 0
    private var moveWatcher: Timer?
    private var retractTask: Task<Void, Never>?
    private var hovering = false
    private var targetObserver: Any?

    init(shelf: Shelf, manager: ShelfManager) {
        self.shelf = shelf
        self.manager = manager
        super.init()
        let hosting = ShelfHostingView(rootView: ShelfView(shelf: shelf, manager: manager, host: nil))
        hosting.rootView = ShelfView(shelf: shelf, manager: manager, host: self)
        // Đo kích thước tự nhiên khi hosting view còn tự co giãn, rồi tắt đi:
        // từ đó cửa sổ đổi cỡ qua `resize(to:)`.
        let natural = hosting.fittingSize
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        hosting.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        panel.contentView = hosting
        if natural.width > 1 { initialSize = natural }
        setFrame(NSRect(origin: .zero, size: initialSize))
        panel.delegate = self
        panel.previewController = self
        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        panel.flagsHandler = { [weak self] flags in
            self?.shelf.optionHeld = flags.intersection(.deviceIndependentFlagsMask) == .option
        }
        // Kéo file tới dải ló ra của kệ đang thu → trượt ra để thả.
        targetObserver = shelf.$targeted.sink { [weak self] targeted in
            guard targeted else { return }
            Task { @MainActor in self?.reveal() }
        }
    }

    var fittingSize: CGSize { initialSize }

    func show(at frame: NSRect) {
        setFrame(frame)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }
    }

    private var visibleFrame: NSRect {
        (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func setFrame(_ frame: NSRect, animate: Bool = false) {
        programmatic += 1
        if animate {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated { self?.programmatic -= 1 }
            })
        } else {
            panel.setFrame(frame, display: true)
            programmatic -= 1
        }
    }

    // MARK: ShelfHost

    /// Giữ mép trên (và mép đang gắn) cố định khi nội dung đổi kích thước.
    func resize(to size: CGSize) {
        let old = panel.frame
        guard abs(old.width - size.width) > 0.5 || abs(old.height - size.height) > 0.5 else { return }
        var frame = NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        if shelf.dockEdge == .right { frame.origin.x = old.maxX - size.width }
        if shelf.dockEdge == nil {
            let v = visibleFrame
            frame.origin.x = min(max(frame.minX, v.minX - ShelfSnapping.inset), v.maxX - frame.width + ShelfSnapping.inset)
        }
        frame.origin.y = max(frame.minY, visibleFrame.minY - ShelfSnapping.inset)
        setFrame(frame)
    }

    func closeShelf() { manager.close(shelf) }

    func dragEnded(urls: [URL], operation: NSDragOperation) {
        manager.dragEnded(from: shelf, operation: operation)
    }

    func dock(_ edge: ShelfSnapping.Edge?) {
        shelf.dockEdge = edge
        shelf.retracted = false
        guard let edge else { return }
        setFrame(ShelfSnapping.revealed(panel.frame, edge: edge, visible: visibleFrame), animate: true)
    }

    /// Kệ tự lùi sang mép gần nhất sau lần thả đầu tiên.
    func moveAside() {
        let edge = ShelfSnapping.nearestEdge(of: panel.frame, in: visibleFrame)
        dock(edge)
        scheduleRetract(after: 0.9, force: true)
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

    // MARK: Gắn mép, thu vào / trượt ra

    private func hoverChanged(_ inside: Bool) {
        hovering = inside
        if inside { reveal() } else { scheduleRetract(after: 0.8) }
    }

    private func reveal() {
        retractTask?.cancel()
        guard let edge = shelf.dockEdge, shelf.retracted else { return }
        shelf.retracted = false
        setFrame(ShelfSnapping.revealed(panel.frame, edge: edge, visible: visibleFrame), animate: true)
    }

    private func scheduleRetract(after delay: Double, force: Bool = false) {
        retractTask?.cancel()
        guard shelf.dockEdge != nil else { return }
        retractTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            self.retract(force: force)
        }
    }

    private func retract(force: Bool) {
        guard let edge = shelf.dockEdge, !shelf.retracted, !shelf.targeted, shelf.busy == nil else { return }
        if !force && (hovering || panel.isKeyWindow && shelf.expanded) { return }
        shelf.retracted = true
        shelf.expanded = false
        setFrame(ShelfSnapping.retracted(panel.frame, edge: edge, visible: visibleFrame), animate: true)
    }

    // MARK: NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        guard programmatic == 0, moveWatcher == nil else { return }
        // Người dùng đang kéo kệ: chờ nhả chuột rồi mới hít/căn hàng.
        moveWatcher = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
                timer.invalidate()
                self?.moveWatcher = nil
                self?.finishUserMove()
            }
        }
    }

    private func finishUserMove() {
        shelf.retracted = false
        guard Prefs.isSnapping, !NSEvent.modifierFlags.contains(.command) else {
            shelf.dockEdge = nil
            return
        }
        let others = manager.controllers.filter { $0 !== self }.map(\.panel.frame)
        let result = ShelfSnapping.snap(panel.frame, visible: visibleFrame, others: others)
        shelf.dockEdge = result.edge
        if result.frame != panel.frame { setFrame(result.frame, animate: true) }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        manager.markActive(shelf)
    }

    func windowDidResignKey(_ notification: Notification) {
        shelf.optionHeld = false
        if !hovering { scheduleRetract(after: 0.8) }
    }

    // MARK: Bàn phím (khi kệ là cửa sổ key)

    private func handleKey(_ event: NSEvent) -> Bool {
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: event.modifierFlags.keyModifiers)
        if let id = ShortcutStore.shelfShortcuts.first(where: { $0.value == combo })?.key, let action = Actions.action(id) {
            Actions.run(action, on: shelf.selectedOrAll, shelf: shelf)
            return true
        }
        let cmd = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 49: // Space
            toggleQuickLook()
        case 51, 117: // Delete, Forward Delete
            shelf.remove(ids: shelf.selection)
        case 53: // Esc
            if shelf.expanded { shelf.expanded = false } else { panel.resignKey() }
        case 0 where cmd: // ⌘A
            shelf.selectAll()
        case 8 where cmd: // ⌘C
            if let copy = Actions.action("copy") { Actions.run(copy, on: shelf.selectedOrAll, shelf: shelf) }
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
