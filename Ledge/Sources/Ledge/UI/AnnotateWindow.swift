import AppKit
import CoreImage
import SwiftUI

/// Trình chú thích / che thông tin trên ảnh: che đen, làm mờ (pixel), tô sáng, khung, mũi tên, chữ.
/// Lưu thành file mới cạnh ảnh gốc.
@MainActor
enum AnnotateWindow {
    private static var windows: [NSWindow] = []

    static func edit(_ url: URL) async -> URL? {
        guard let image = try? ImageOps.image(url, maxPixel: 6000) else { return nil }
        let model = AnnotateModel(image: image, source: url)
        return await withCheckedContinuation { cont in
            let fit = fitted(CGSize(width: image.width, height: image.height), in: CGSize(width: 980, height: 680))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: max(fit.width, 560), height: fit.height + 64),
                                  styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = LF("Annotate “%@”", url.lastPathComponent)
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            var done = false
            let finish: (URL?) -> Void = { result in
                guard !done else { return }
                done = true
                window.orderOut(nil)
                windows.removeAll { $0 === window }
                cont.resume(returning: result)
            }
            window.contentViewController = NSHostingController(rootView: AnnotateView(model: model, finish: finish))
            let closer = PanelCloseObserver(panel: window) { finish(nil) }
            objc_setAssociatedObject(window, &PanelCloseObserver.key, closer, .OBJC_ASSOCIATION_RETAIN)
            windows.append(window)
            window.center()
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }

    static func fitted(_ size: CGSize, in box: CGSize) -> CGSize {
        let s = min(box.width / size.width, box.height / size.height, 1)
        return CGSize(width: size.width * s, height: size.height * s)
    }
}

enum AnnotationTool: String, CaseIterable, Identifiable {
    case redact, pixelate, highlight, rectangle, arrow, text
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .redact: "rectangle.fill"
        case .pixelate: "checkerboard.rectangle"
        case .highlight: "highlighter"
        case .rectangle: "rectangle"
        case .arrow: "arrow.up.right"
        case .text: "textformat"
        }
    }
    var title: String {
        switch self {
        case .redact: L("Redact")
        case .pixelate: L("Pixelate")
        case .highlight: L("Highlight")
        case .rectangle: L("Rectangle")
        case .arrow: L("Arrow")
        case .text: L("Text")
        }
    }
}

/// Một nét vẽ, toạ độ chuẩn hoá 0…1 theo ảnh, gốc trên-trái.
struct AnnotationMark: Identifiable {
    let id = UUID()
    var tool: AnnotationTool
    var start: CGPoint
    var end: CGPoint
    var color: NSColor
    var text = ""

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }
}

@MainActor
final class AnnotateModel: ObservableObject {
    let image: CGImage
    let source: URL
    /// Bản làm mờ dạng pixel của cả ảnh, dùng để vẽ vùng "Pixelate".
    let pixelated: CGImage?
    @Published var tool: AnnotationTool = .redact
    @Published var color = Color.red
    @Published var marks: [AnnotationMark] = []
    @Published var draft: AnnotationMark?

    init(image: CGImage, source: URL) {
        self.image = image
        self.source = source
        let ci = CIImage(cgImage: image)
        let filter = CIFilter(name: "CIPixellate", parameters: [
            kCIInputImageKey: ci.clampedToExtent(),
            kCIInputScaleKey: max(Double(max(image.width, image.height)) / 60, 8),
        ])
        pixelated = filter?.outputImage.flatMap { CIContext().createCGImage($0, from: ci.extent) }
    }

    var size: CGSize { CGSize(width: image.width, height: image.height) }

    func undo() { if !marks.isEmpty { marks.removeLast() } }

    /// Vẽ ảnh + mọi nét ở độ phân giải gốc.
    func render() -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(image, in: full)
        // Đổi sang toạ độ gốc trên-trái cho khớp với nét đã lưu.
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        let gc = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gc
        for mark in marks { draw(mark, in: ctx, size: CGSize(width: w, height: h)) }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private func draw(_ m: AnnotationMark, in ctx: CGContext, size: CGSize) {
        let r = CGRect(x: m.rect.minX * size.width, y: m.rect.minY * size.height,
                       width: m.rect.width * size.width, height: m.rect.height * size.height)
        let line = max(size.width, size.height) * 0.005
        switch m.tool {
        case .redact:
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fill(r)
        case .pixelate:
            guard let pixelated else { return }
            ctx.saveGState()
            ctx.clip(to: r)
            // Ảnh vẽ theo gốc dưới-trái: lật lại trong vùng cắt.
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(pixelated, in: CGRect(origin: .zero, size: size))
            ctx.restoreGState()
        case .highlight:
            ctx.setFillColor(m.color.withAlphaComponent(0.35).cgColor)
            ctx.fill(r)
        case .rectangle:
            ctx.setStrokeColor(m.color.cgColor)
            ctx.setLineWidth(line)
            ctx.stroke(r)
        case .arrow:
            let a = CGPoint(x: m.start.x * size.width, y: m.start.y * size.height)
            let b = CGPoint(x: m.end.x * size.width, y: m.end.y * size.height)
            ctx.setStrokeColor(m.color.cgColor)
            ctx.setFillColor(m.color.cgColor)
            ctx.setLineWidth(line)
            ctx.setLineCap(.round)
            ctx.addPath(Self.arrowPath(from: a, to: b, head: line * 5))
            ctx.drawPath(using: .fillStroke)
        case .text:
            let font = NSFont.systemFont(ofSize: size.height * 0.04, weight: .bold)
            let attr = NSAttributedString(string: m.text, attributes: [.font: font, .foregroundColor: m.color])
            attr.draw(at: CGPoint(x: m.start.x * size.width, y: m.start.y * size.height))
        }
    }

    static func arrowPath(from a: CGPoint, to b: CGPoint, head: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a)
        p.addLine(to: b)
        let angle = atan2(b.y - a.y, b.x - a.x)
        let l = CGPoint(x: b.x - head * cos(angle - .pi / 7), y: b.y - head * sin(angle - .pi / 7))
        let r = CGPoint(x: b.x - head * cos(angle + .pi / 7), y: b.y - head * sin(angle + .pi / 7))
        p.move(to: b)
        p.addLine(to: l)
        p.addLine(to: r)
        p.closeSubpath()
        return p
    }
}

private struct AnnotateView: View {
    @ObservedObject var model: AnnotateModel
    let finish: (URL?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("", selection: $model.tool) {
                    ForEach(AnnotationTool.allCases) { tool in
                        Image(systemName: tool.symbol).help(tool.title).tag(tool)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
                ColorPicker("", selection: $model.color).labelsHidden()
                Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .keyboardShortcut("z")
                    .disabled(model.marks.isEmpty)
                    .help(L("Undo"))
                Spacer()
                Button(L("Copy")) {
                    guard let img = model.render() else { return }
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.writeObjects([NSImage(cgImage: img, size: .zero)])
                }
                Button(L("Cancel")) { finish(nil) }.keyboardShortcut(.cancelAction)
                Button(L("Save")) { save() }
                    .keyboardShortcut("s")
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 14)
            .padding(.top, 30)
            .padding(.bottom, 8)

            GeometryReader { geo in
                let fit = AnnotateWindow.fitted(model.size, in: geo.size)
                let origin = CGPoint(x: (geo.size.width - fit.width) / 2, y: (geo.size.height - fit.height) / 2)
                ZStack(alignment: .topLeading) {
                    Image(decorative: model.image, scale: 1).resizable().frame(width: fit.width, height: fit.height)
                    Canvas { ctx, size in
                        for mark in model.marks + (model.draft.map { [$0] } ?? []) { draw(mark, ctx: &ctx, size: size) }
                    }
                    .frame(width: fit.width, height: fit.height)
                    .contentShape(Rectangle())
                    .gesture(drawGesture(size: fit))
                }
                .offset(x: origin.x, y: origin.y)
            }
            .background(Color.black.opacity(0.06))
        }
        .frame(minWidth: 560, minHeight: 360)
    }

    private func normalized(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: min(max(p.x / size.width, 0), 1), y: min(max(p.y / size.height, 0), 1))
    }

    private func drawGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard model.tool != .text else { return }
                let start = normalized(value.startLocation, size)
                model.draft = AnnotationMark(tool: model.tool, start: start, end: normalized(value.location, size),
                                             color: NSColor(model.color))
            }
            .onEnded { value in
                if model.tool == .text {
                    let point = normalized(value.location, size)
                    let color = NSColor(model.color)
                    Task { @MainActor in
                        if let text = await Prompt.text(title: L("Add Text"), message: L("Text to place on the image")) {
                            model.marks.append(AnnotationMark(tool: .text, start: point, end: point, color: color, text: text))
                        }
                    }
                    return
                }
                if var mark = model.draft {
                    mark.end = normalized(value.location, size)
                    if mark.rect.width > 0.003 || mark.rect.height > 0.003 { model.marks.append(mark) }
                }
                model.draft = nil
            }
    }

    private func draw(_ m: AnnotationMark, ctx: inout GraphicsContext, size: CGSize) {
        let r = CGRect(x: m.rect.minX * size.width, y: m.rect.minY * size.height,
                       width: m.rect.width * size.width, height: m.rect.height * size.height)
        let color = Color(nsColor: m.color)
        switch m.tool {
        case .redact:
            ctx.fill(Path(r), with: .color(.black))
        case .pixelate:
            if let pix = model.pixelated {
                var c = ctx
                c.clip(to: Path(r))
                c.draw(Image(decorative: pix, scale: 1), in: CGRect(origin: .zero, size: size))
            }
        case .highlight:
            ctx.fill(Path(r), with: .color(color.opacity(0.35)))
        case .rectangle:
            ctx.stroke(Path(r), with: .color(color), lineWidth: 3)
        case .arrow:
            let a = CGPoint(x: m.start.x * size.width, y: m.start.y * size.height)
            let b = CGPoint(x: m.end.x * size.width, y: m.end.y * size.height)
            let path = Path(AnnotateModel.arrowPath(from: a, to: b, head: 14))
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            ctx.fill(path, with: .color(color))
        case .text:
            let p = CGPoint(x: m.start.x * size.width, y: m.start.y * size.height)
            ctx.draw(Text(m.text).font(.system(size: size.height * 0.04, weight: .bold)).foregroundStyle(color),
                     at: p, anchor: .topLeading)
        }
    }

    private func save() {
        guard let img = model.render() else { return }
        let src = model.source
        let type = ImageOps.writableType(for: src)
        let dest = Outputs.url(near: src, name: "\(Outputs.stem(src)) (\(L("annotated")))",
                               ext: type.preferredFilenameExtension ?? "png")
        do {
            try ImageOps.write(img, to: dest, type: type, quality: 0.92)
            finish(dest)
        } catch {
            NSSound.beep()
        }
    }
}
