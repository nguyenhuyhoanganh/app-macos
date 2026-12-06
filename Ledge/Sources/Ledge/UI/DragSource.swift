import AppKit
import SwiftUI

/// Lớp AppKit phủ lên một vùng SwiftUI để kéo NHIỀU file ra ngoài cùng lúc (SwiftUI `onDrag`
/// chỉ kéo được một mục), đồng thời nhận click, double-click và menu chuột phải.
struct DragSource: NSViewRepresentable {
    var urls: () -> [URL]
    var preview: () -> NSImage? = { nil }
    var onClick: (NSEvent.ModifierFlags) -> Void = { _ in }
    var onDoubleClick: () -> Void = {}
    var menu: () -> NSMenu? = { nil }
    var onEnded: ([URL], NSDragOperation) -> Void = { _, _ in }

    func makeNSView(context: Context) -> DragSourceView {
        let view = DragSourceView()
        view.config = self
        return view
    }

    func updateNSView(_ view: DragSourceView, context: Context) {
        view.config = self
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var config: DragSource?
    private var mouseDown: NSEvent?
    private var dragging = false
    private var draggedURLs: [URL] = []

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDown = event
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDown, !dragging, let config else { return }
        let a = down.locationInWindow, b = event.locationInWindow
        guard hypot(b.x - a.x, b.y - a.y) > 4 else { return }
        let urls = config.urls()
        guard !urls.isEmpty else { return }
        dragging = true
        draggedURLs = urls

        let start = convert(a, from: nil)
        let side: CGFloat = 72
        let items = urls.enumerated().map { index, url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let image = (index == 0 ? config.preview() : nil)
                ?? Thumbnails.shared.cached(url)
                ?? NSWorkspace.shared.icon(forFile: url.path)
            let offset = CGFloat(min(index, 4)) * 4
            item.setDraggingFrame(NSRect(x: start.x - side / 2 + offset, y: start.y - side / 2 - offset,
                                         width: side, height: side), contents: image)
            return item
        }
        let session = beginDraggingSession(with: items, event: down, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDown = nil }
        guard !dragging, let config else { return }
        if event.clickCount >= 2 { config.onDoubleClick() } else { config.onClick(event.modifierFlags) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { config?.menu() }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // "Luôn copy khi kéo ra": chỉ cho phép copy, Finder sẽ không chuyển file gốc đi.
        guard context == .outsideApplication else { return [.copy, .generic] }
        return Prefs.alwaysCopiesOut ? [.copy] : [.copy, .move, .link, .generic, .delete]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        let urls = draggedURLs
        dragging = false
        mouseDown = nil
        draggedURLs = []
        config?.onEnded(urls, operation)
    }
}
