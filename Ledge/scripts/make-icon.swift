#!/usr/bin/env swift
// Vẽ icon Ledge (hình vuông viền liền, một cục vuông nhỏ ở góc trên-trái) bằng CoreGraphics, xuất
// Resources/AppIcon.icns, PNG các cỡ vào Resources/Icons/ và icon cho Alfred, Raycast.
// Hình vuông có tâm ở (512, 512); cỡ 16 và 32 px canh nét đúng điểm ảnh để không bị nhoè.
// Chạy: swift scripts/make-icon.swift
import AppKit
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let resources = root.appendingPathComponent("Resources")
let iconsDir = resources.appendingPathComponent("Icons")
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Hình vuông bo góc, tâm ở giữa icon.
func square(_ side: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: 512 - side / 2, y: 512 - side / 2, width: side, height: side),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// Khung vuông viền liền và cục vuông nhỏ nằm bên trong, sát góc trên-trái.
struct Mark {
    var side: CGFloat, line: CGFloat, radius: CGFloat
    /// Khoảng hở từ mép trong của khung tới cục vuông, đều nhau ở cạnh trên và cạnh trái.
    var gap: CGFloat
    var block: CGFloat, blockRadius: CGFloat

    var frame: CGPath {
        let path = CGMutablePath()
        path.addPath(square(side, radius))
        path.addPath(square(side - 2 * line, max(radius - line, 0)))
        return path // tô theo luật chẵn-lẻ: chỉ còn phần viền
    }

    var blockPath: CGPath {
        let at = 512 - side / 2 + line + gap
        return CGPath(roundedRect: CGRect(x: at, y: at, width: block, height: block),
                      cornerWidth: blockRadius, cornerHeight: blockRadius, transform: nil)
    }

    /// Cỡ theo ảnh. 16 px: viền 1, hở 1, cục 3. 32 px: viền 1, hở 2, cục 6.
    static func fitting(_ size: CGFloat) -> Mark {
        let px = 1024 / size
        switch size {
        case ...16: return Mark(side: 10 * px, line: px, radius: 2 * px, gap: px, block: 3 * px, blockRadius: 0)
        case ...32: return Mark(side: 20 * px, line: px, radius: 5 * px, gap: 2 * px, block: 6 * px, blockRadius: px)
        default: return Mark(side: 600, line: 28, radius: 148, gap: 60, block: 178, blockRadius: 50)
        }
    }
}

struct Style {
    var plateTop: UInt32, plateBottom: UInt32, line: UInt32, blockTop: UInt32, blockBottom: UInt32, lineShadow: CGFloat
}
let style = Style(plateTop: 0x5B8CFF, plateBottom: 0x2B45E0, line: 0xFFFFFF, blockTop: 0xFFD75E, blockBottom: 0xFFB020, lineShadow: 0.30)

func drawIcon(in ctx: CGContext, size: CGFloat) {
    let k = size / 1024
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: k, y: -k)

    func fill(_ path: CGPath, _ c: CGColor) { ctx.addPath(path); ctx.setFillColor(c); ctx.fillPath() }
    func fill(_ path: CGPath, top: CGColor, bottom: CGColor) {
        let b = path.boundingBox
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.drawLinearGradient(CGGradient(colorsSpace: sRGB, colors: [top, bottom] as CFArray, locations: [0, 1])!,
                               start: CGPoint(x: b.midX, y: b.minY), end: CGPoint(x: b.midX, y: b.maxY), options: [])
        ctx.restoreGState()
    }
    /// Bóng đổ xuống dưới. Offset và blur của CoreGraphics không theo CTM nên tự nhân tỉ lệ.
    func shadowed(_ path: CGPath, _ c: CGColor, drop: CGFloat, blur: CGFloat, shadow: CGColor) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -drop * k), blur: blur * k, color: shadow)
        fill(path, c)
        ctx.restoreGState()
    }
    /// Viền phản sáng phía trong, sáng ở trên và mờ dần xuống dưới.
    func rim(_ path: CGPath, width: CGFloat, top: CGFloat, bottom: CGFloat) {
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        fill(path.copy(strokingWithWidth: width * 2, lineCap: .butt, lineJoin: .round, miterLimit: 1),
             top: color(0xFFFFFF, top), bottom: color(0xFFFFFF, bottom))
        ctx.restoreGState()
    }

    // Nền.
    let plate = square(824, 186)
    shadowed(plate, color(style.plateBottom), drop: 14, blur: 30, shadow: color(0x0B1640, 0.30))
    fill(plate, top: color(style.plateTop), bottom: color(style.plateBottom))
    rim(plate, width: 5, top: 0.75, bottom: 0.10)

    let mark = Mark.fitting(size)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8 * k), blur: 20 * k, color: color(0x0A1550, style.lineShadow))
    ctx.setFillColor(color(style.line))
    ctx.addPath(mark.frame); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()

    shadowed(mark.blockPath, color(style.blockBottom), drop: 8, blur: 20, shadow: color(0x0A1550, style.lineShadow))
    fill(mark.blockPath, top: color(style.blockTop), bottom: color(style.blockBottom))
}

func png(size: Int) -> Data {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    drawIcon(in: ctx, size: CGFloat(size))
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = fm.temporaryDirectory.appendingPathComponent("Ledge-\(UUID().uuidString).iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
try fm.createDirectory(at: iconsDir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try png(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
for size in [16, 32, 64, 128, 256, 1024] {
    try png(size: size).write(to: iconsDir.appendingPathComponent("AppIcon-\(size).png"))
}
try png(size: 256).write(to: root.appendingPathComponent("Integrations/Alfred/icon.png"))
try png(size: 64).write(to: root.appendingPathComponent("Integrations/Raycast/ledge.png"))

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try p.run()
p.waitUntilExit()
try? fm.removeItem(at: iconset)
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
