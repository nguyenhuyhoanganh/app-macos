import AppKit
import PDFKit
import SwiftUI

/// Cửa sổ thông tin file (thay cho Get Info của Finder, không cần quyền điều khiển Finder).
@MainActor
enum InfoWindow {
    private static var windows: [NSWindow] = []

    static func show(items: [ShelfItem]) {
        for (i, item) in items.prefix(8).enumerated() {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 300),
                                 styleMask: [.titled, .closable, .fullSizeContentView, .utilityWindow],
                                 backing: .buffered, defer: false)
            window.title = item.name
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.contentViewController = NSHostingController(rootView: InfoView(item: item))
            window.center()
            window.setFrameOrigin(NSPoint(x: window.frame.minX + CGFloat(i) * 24, y: window.frame.minY - CGFloat(i) * 24))
            windows.removeAll { !$0.isVisible }
            windows.append(window)
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }
}

private struct InfoView: View {
    let item: ShelfItem

    private var rows: [(String, String)] {
        let v = try? item.url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey,
                                                      .totalFileAllocatedSizeKey, .fileSizeKey])
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        var r: [(String, String)] = [(L("Kind"), item.kind)]
        if let size = v?.fileSize ?? item.size.map(Int.init) {
            r.append((L("Size"), ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)))
        }
        if item.isImageFile, let px = ImageOps.pixelSize(item.url) {
            r.append((L("Dimensions"), "\(Int(px.width)) × \(Int(px.height))"))
        }
        if item.isPDF, let doc = PDFDocument(url: item.url) {
            r.append((L("Pages"), "\(doc.pageCount)"))
        }
        if let d = v?.creationDate { r.append((L("Created"), df.string(from: d))) }
        if let d = v?.contentModificationDate { r.append((L("Modified"), df.string(from: d))) }
        r.append((L("Where"), item.url.deletingLastPathComponent().path))
        return r
    }

    var body: some View {
        VStack(spacing: 14) {
            ThumbnailView(url: item.url).frame(width: 96, height: 96)
            Text(item.name).font(.headline).lineLimit(2).multilineTextAlignment(.center)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 6) {
                ForEach(rows, id: \.0) { label, value in
                    GridRow {
                        Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        Text(value).textSelection(.enabled).lineLimit(3)
                    }
                }
            }
            .font(.system(size: 12))
            HStack {
                Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                Button(L("Open")) { NSWorkspace.shared.open(item.url) }
            }
        }
        .padding(20)
        .padding(.top, 10)
        .frame(width: 340)
    }
}
