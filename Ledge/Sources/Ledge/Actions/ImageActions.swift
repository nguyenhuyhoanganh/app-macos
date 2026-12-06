import AppKit
import LedgeCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum ImageActions {
    private static let image: (ShelfItem) -> Bool = { $0.isImageFile }

    static let all: [ShelfAction] = [
        ShelfAction(id: "resize", titleKey: "Resize…", symbol: "arrow.up.left.and.arrow.down.right", group: .image,
                    accepts: image, long: true) { items, _ in
            let model = ResizeModel()
            let ok = await Prompt.ask(title: L("Resize Images"), okTitle: L("Resize")) { ResizeView(model: model) }
            guard ok else { return .cancelled }
            let urls = items.map(\.url)
            let (maxPixel, scale, label) = (model.maxPixel, model.scale, model.label)
            let outs = try await Task.detached {
                try urls.map { url in
                    let dest = Outputs.url(near: url, name: "\(Outputs.stem(url)) (\(label))", ext: url.pathExtension)
                    try ImageOps.resize(url, maxPixel: maxPixel, scale: scale, to: dest)
                    return dest
                }
            }.value
            return .outputs(outs)
        },
        ShelfAction(id: "convert", titleKey: "Convert Format…", symbol: "arrow.triangle.2.circlepath", group: .image,
                    accepts: image, long: true) { items, _ in
            let model = FormatModel(compress: false)
            let ok = await Prompt.ask(title: L("Convert Images"), okTitle: L("Convert")) { FormatView(model: model) }
            guard ok else { return .cancelled }
            return .outputs(try await convert(items, model: model, suffix: nil))
        },
        ShelfAction(id: "compress", titleKey: "Compress…", symbol: "rectangle.compress.vertical", group: .image,
                    accepts: image, long: true) { items, _ in
            let model = FormatModel(compress: true)
            let ok = await Prompt.ask(title: L("Compress Images"), okTitle: L("Compress")) { FormatView(model: model) }
            guard ok else { return .cancelled }
            return .outputs(try await convert(items, model: model, suffix: L("compressed")))
        },
        ShelfAction(id: "toPDF", titleKey: "Images to PDF", symbol: "doc.richtext", group: .image,
                    accepts: image, long: true) { items, _ in
            let urls = items.map(\.url)
            let name = urls.count == 1 ? Outputs.stem(urls[0]) : L("Images")
            let dest = Outputs.url(near: urls.first, name: name, ext: "pdf")
            try await Task.detached { try ImageOps.pdf(from: urls, to: dest) }.value
            return .outputs([dest])
        },
        ShelfAction(id: "stitchV", titleKey: "Stitch Vertically", symbol: "rectangle.split.1x2", group: .image,
                    accepts: image, minCount: 2, long: true) { items, _ in
            try await stitch(items, vertical: true)
        },
        ShelfAction(id: "stitchH", titleKey: "Stitch Horizontally", symbol: "rectangle.split.2x1", group: .image,
                    accepts: image, minCount: 2, long: true) { items, _ in
            try await stitch(items, vertical: false)
        },
        ShelfAction(id: "stripMetadata", titleKey: "Remove Metadata", symbol: "eye.slash", group: .image,
                    accepts: image, long: true) { items, _ in
            let urls = items.map(\.url)
            let suffix = L("no metadata")
            let outs = try await Task.detached {
                try urls.map { url in
                    let dest = Outputs.url(near: url, name: "\(Outputs.stem(url)) (\(suffix))", ext: url.pathExtension)
                    try ImageOps.stripMetadata(url, to: dest)
                    return dest
                }
            }.value
            return .outputs(outs)
        },
        ShelfAction(id: "wallpaper", titleKey: "Set as Desktop Picture", symbol: "photo.on.rectangle", group: .image,
                    accepts: image) { items, shelf in
            guard let url = items.first?.url else { return .cancelled }
            for screen in NSScreen.screens {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            }
            shelf.flash(L("Desktop picture set"))
            return .done
        },
        ShelfAction(id: "ocr", titleKey: "Extract Text (OCR)", symbol: "text.viewfinder", group: .image,
                    accepts: image, long: true) { items, shelf in
            let urls = items.map(\.url)
            let text = try await Task.detached {
                try urls.map(ImageOps.recognizeText).filter { !$0.isEmpty }.joined(separator: "\n\n")
            }.value
            guard !text.isEmpty else { shelf.flash(L("No text found")); return .done }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            let dest = Outputs.url(near: nil, name: "\(Outputs.stem(urls[0])) (\(L("text")))", ext: "txt")
            try text.write(to: dest, atomically: true, encoding: .utf8)
            shelf.flash(L("Text copied"))
            return .outputs([dest])
        },
        ShelfAction(id: "annotate", titleKey: "Annotate & Redact…", symbol: "pencil.tip.crop.circle", group: .image,
                    accepts: image) { items, _ in
            guard let item = items.first else { return .cancelled }
            if let out = await AnnotateWindow.edit(item.url) { return .outputs([out]) }
            return .cancelled
        },
    ]

    private static func convert(_ items: [ShelfItem], model: FormatModel, suffix: String?) async throws -> [URL] {
        let urls = items.map(\.url)
        let quality = model.quality
        let chosen = model.format
        return try await Task.detached {
            try urls.map { url in
                let type = chosen.type ?? ImageOps.writableType(for: url)
                let ext = type.preferredFilenameExtension ?? url.pathExtension
                let name = suffix.map { "\(Outputs.stem(url)) (\($0))" } ?? Outputs.stem(url)
                let dest = Outputs.url(near: url, name: name, ext: ext)
                try ImageOps.convert(url, to: dest, type: type, quality: quality)
                return dest
            }
        }.value
    }

    private static func stitch(_ items: [ShelfItem], vertical: Bool) async throws -> ActionOutcome {
        let urls = items.map(\.url)
        let dest = Outputs.url(near: urls.first, name: L("Stitched"), ext: "png")
        try await Task.detached { try ImageOps.stitch(urls, vertical: vertical, to: dest) }.value
        return .outputs([dest])
    }
}

// MARK: - Hộp thoại tham số

@MainActor
final class ResizeModel: ObservableObject {
    enum Mode: String, CaseIterable { case longEdge, percent }
    @Published var mode: Mode = .longEdge
    @Published var pixels = 1920
    @Published var percent = 50

    var maxPixel: Int? { mode == .longEdge ? pixels : nil }
    var scale: Double? { mode == .percent ? Double(percent) / 100 : nil }
    var label: String { mode == .longEdge ? "\(pixels)px" : "\(percent)%" }
}

private struct ResizeView: View {
    @ObservedObject var model: ResizeModel
    var body: some View {
        Form {
            Picker(L("Resize by"), selection: $model.mode) {
                Text(L("Longest side")).tag(ResizeModel.Mode.longEdge)
                Text(L("Percentage")).tag(ResizeModel.Mode.percent)
            }
            .pickerStyle(.segmented)
            if model.mode == .longEdge {
                Picker(L("Longest side"), selection: $model.pixels) {
                    ForEach([640, 800, 1024, 1280, 1600, 1920, 2560, 3840], id: \.self) { Text("\($0) px").tag($0) }
                }
            } else {
                Picker(L("Percentage"), selection: $model.percent) {
                    ForEach([10, 25, 33, 50, 66, 75], id: \.self) { Text("\($0)%").tag($0) }
                }
            }
            Text(L("Images are never enlarged. New files are saved next to the originals."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

@MainActor
final class FormatModel: ObservableObject {
    enum Format: String, CaseIterable, Identifiable {
        case keep, jpeg, heic, png, tiff
        var id: String { rawValue }
        var type: UTType? {
            switch self {
            case .keep: nil
            case .jpeg: .jpeg
            case .heic: .heic
            case .png: .png
            case .tiff: .tiff
            }
        }
        var title: String { self == .keep ? L("Same as original") : rawValue.uppercased() }
        var lossy: Bool { self == .jpeg || self == .heic || self == .keep }
    }
    let compress: Bool
    @Published var format: Format
    @Published var quality = 0.7

    init(compress: Bool) {
        self.compress = compress
        format = compress ? .keep : .jpeg
        quality = compress ? 0.6 : 0.85
    }
}

private struct FormatView: View {
    @ObservedObject var model: FormatModel
    var body: some View {
        Form {
            Picker(L("Format"), selection: $model.format) {
                ForEach(FormatModel.Format.allCases.filter { model.compress || $0 != .keep }) { Text($0.title).tag($0) }
            }
            if model.format.lossy {
                LabeledContent(L("Quality")) {
                    HStack {
                        Slider(value: $model.quality, in: 0.2...1)
                        Text("\(Int(model.quality * 100))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
            Text(model.compress
                 ? L("JPEG and HEIC are re-encoded at this quality. PNG is re-saved without extra data.")
                 : L("New files are saved next to the originals."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
