#!/usr/bin/env swift
// Vẽ icon Ledge (khung vuông viền liền, một cục vuông kính ở góc trên-trái) bằng CoreGraphics, xuất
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

/// Bảng màu: nền chuyển chéo ba màu, màu bóng đổ cùng tông nền, cục vuông và quầng sáng của nó.
struct Style {
    var plateLight: UInt32, plateMid: UInt32, plateDeep: UInt32
    /// Màu bóng đổ (tông đậm của nền, đẹp hơn bóng xám).
    var shade: UInt32
    var blockTop: UInt32, blockBottom: UInt32, blockGlow: UInt32
}
/// Nền cam san hô chuyển sang hồng, cục vuông xanh bạc hà như kính (màu bổ sung nên nổi bật).
let style = Style(plateLight: 0xFFB36B, plateMid: 0xFF6A55, plateDeep: 0xE0306E, shade: 0x6E0F2E,
                  blockTop: 0x9BFFE4, blockBottom: 0x1FC9A4, blockGlow: 0x6FFFE0)

func drawIcon(in ctx: CGContext, size: CGFloat) {
    let k = size / 1024
    let detailed = size >= 64 // cỡ nhỏ bỏ vệt sáng, kính mờ để hình không bị nhoè
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: k, y: -k)

    func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
        CGGradient(colorsSpace: sRGB, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
    }
    func clipped(_ path: CGPath, _ draw: () -> Void) {
        ctx.saveGState(); ctx.addPath(path); ctx.clip(); draw(); ctx.restoreGState()
    }
    func fill(_ path: CGPath, _ c: CGColor) { ctx.addPath(path); ctx.setFillColor(c); ctx.fillPath() }
    func fill(_ path: CGPath, top: CGColor, bottom: CGColor) {
        let b = path.boundingBox
        clipped(path) {
            ctx.drawLinearGradient(gradient([(top, 0), (bottom, 1)]), start: CGPoint(x: b.midX, y: b.minY),
                                   end: CGPoint(x: b.midX, y: b.maxY), options: [])
        }
    }
    /// Bóng đổ xuống dưới. Offset và blur của CoreGraphics không theo CTM nên tự nhân tỉ lệ.
    func shadow(_ drop: CGFloat, _ blur: CGFloat, _ c: CGColor, _ draw: () -> Void) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -drop * k), blur: blur * k, color: c)
        draw()
        ctx.restoreGState()
    }
    /// Viền phản sáng phía trong, sáng ở trên và mờ dần xuống dưới.
    func rim(_ path: CGPath, width: CGFloat, top: CGFloat, bottom: CGFloat) {
        clipped(path) {
            fill(path.copy(strokingWithWidth: width * 2, lineCap: .butt, lineJoin: .round, miterLimit: 1),
                 top: color(0xFFFFFF, top), bottom: color(0xFFFFFF, bottom))
        }
    }

    // Nền: chuyển chéo ba màu, một vùng sáng ở góc trên-trái, tối dần ở đáy.
    let plate = square(824, 186)
    shadow(16, 34, color(style.shade, 0.35)) { fill(plate, color(style.plateDeep)) }
    clipped(plate) {
        ctx.drawLinearGradient(gradient([(color(style.plateLight), 0), (color(style.plateMid), 0.5),
                                         (color(style.plateDeep), 1)]),
                               start: CGPoint(x: 160, y: 100), end: CGPoint(x: 864, y: 924), options: [])
        if detailed {
            ctx.drawRadialGradient(gradient([(color(0xFFFFFF, 0.30), 0), (color(0xFFFFFF, 0), 1)]),
                                   startCenter: CGPoint(x: 340, y: 190), startRadius: 0,
                                   endCenter: CGPoint(x: 340, y: 190), endRadius: 640, options: [])
            ctx.drawLinearGradient(gradient([(color(style.shade, 0), 0), (color(style.shade, 0.16), 1)]),
                                   start: CGPoint(x: 512, y: 600), end: CGPoint(x: 512, y: 924), options: [])
        }
    }
    rim(plate, width: 5, top: 0.8, bottom: 0.08)

    let mark = Mark.fitting(size)

    // Lớp kính mờ bên trong khung.
    if detailed {
        let inside = square(mark.side - 2 * mark.line, max(mark.radius - mark.line, 0))
        fill(inside, top: color(0xFFFFFF, 0.20), bottom: color(0xFFFFFF, 0.06))
    }

    // Khung trắng, bóng đổ cùng tông nền.
    shadow(10, 26, color(style.shade, 0.32)) {
        ctx.addPath(mark.frame); ctx.setFillColor(color(0xFFFFFF)); ctx.fillPath(using: .evenOdd)
    }

    // Cục vuông: quầng sáng, thân chuyển màu, vệt phản sáng nửa trên, viền sáng.
    let block = mark.blockPath, bb = block.boundingBox
    if detailed {
        shadow(0, 70, color(style.blockGlow, 0.55)) { fill(block, color(style.blockBottom)) }
    }
    shadow(12, 26, color(style.shade, 0.40)) { fill(block, color(style.blockBottom)) }
    fill(block, top: color(style.blockTop), bottom: color(style.blockBottom))
    if detailed {
        clipped(block) {
            let shine = CGPath(roundedRect: CGRect(x: bb.minX + 10, y: bb.minY + 8, width: bb.width - 20,
                                                   height: bb.height * 0.46),
                               cornerWidth: 40, cornerHeight: 40, transform: nil)
            fill(shine, top: color(0xFFFFFF, 0.65), bottom: color(0xFFFFFF, 0))
        }
        rim(block, width: 4, top: 0.95, bottom: 0.35)
    }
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
