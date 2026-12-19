#!/usr/bin/env swift
// Vẽ icon app Ledge (hai quyển vở cùng tông than chì nghiêng chéo nhau, đè lên nhau như copy/paste)
// bằng CoreGraphics, xuất Resources/AppIcon.icns, PNG các cỡ vào Resources/Icons/ và icon cho Alfred, Raycast.
// Hai quyển cùng cỡ, nghiêng đối xứng một góc như nhau; khung bao của cả cụm được dời về đúng tâm
// (512, 512) nên icon cân. Cỡ nhỏ bỏ chi tiết để không bị nhoè.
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

/// Hai quyển vở cùng cỡ nghiêng chéo nhau: quyển sau nghiêng sang phải ở phía trên-phải,
/// quyển trước nghiêng sang trái ở phía dưới-trái, cùng một góc.
struct Notebooks {
    var width: CGFloat, height: CGFloat, radius: CGFloat
    /// Góc nghiêng (độ) của mỗi quyển, đối xứng.
    var angle: CGFloat
    /// Khoảng cách giữa tâm hai quyển theo ngang và dọc.
    var dx: CGFloat, dy: CGFloat

    struct Book {
        var center: CGPoint
        var angle: CGFloat
        var transform: CGAffineTransform {
            CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle * .pi / 180)
        }
    }

    /// Hình chữ nhật bo góc của một quyển, đặt quanh gốc toạ độ (vẽ sau khi áp `transform`).
    var local: CGRect { CGRect(x: -width / 2, y: -height / 2, width: width, height: height) }
    var localPath: CGPath { CGPath(roundedRect: local, cornerWidth: radius, cornerHeight: radius, transform: nil) }

    /// Hai quyển, đã dời để khung bao của cả cụm nằm đúng tâm icon.
    var books: (back: Book, front: Book) {
        var back = Book(center: CGPoint(x: dx / 2, y: -dy / 2), angle: angle)
        var front = Book(center: CGPoint(x: -dx / 2, y: dy / 2), angle: -angle)
        var t1 = back.transform, t2 = front.transform
        let box = localPath.copy(using: &t1)!.boundingBoxOfPath.union(localPath.copy(using: &t2)!.boundingBoxOfPath)
        let shift = CGPoint(x: 512 - box.midX, y: 512 - box.midY)
        back.center.x += shift.x; back.center.y += shift.y
        front.center.x += shift.x; front.center.y += shift.y
        return (back, front)
    }

    static func fitting(_ size: CGFloat) -> Notebooks {
        size <= 16 ? Notebooks(width: 420, height: 540, radius: 80, angle: 10, dx: 130, dy: 70)
                   : Notebooks(width: 400, height: 520, radius: 68, angle: 11, dx: 124, dy: 70)
    }
}

/// Bảng màu: nền chuyển chéo ba màu, màu bóng đổ cùng tông nền, màu của hai quyển vở.
struct Style {
    var plateLight: UInt32, plateMid: UInt32, plateDeep: UInt32
    /// Màu bóng đổ (tông đậm của nền, đẹp hơn bóng xám).
    var shade: UInt32
    var backTop: UInt32, backBottom: UInt32, frontTop: UInt32, frontBottom: UInt32
    /// Màu lỗ gáy và dòng chữ trên bìa (trắng trên bìa màu, màu nền trên bìa sáng).
    var ink: UInt32 = 0xFFFFFF
}
/// Một tông than chì: nền đậm, quyển sau xám nhạt hơn, quyển trước gần trắng ánh xám,
/// gáy và dòng chữ cùng màu nền (mẫu "Than chì" trên canvas thiết kế).
let style: Style = {
    var s = Style(plateLight: 0x626877, plateMid: 0x2E313B, plateDeep: 0x15161C, shade: 0x000000,
                  backTop: 0xA3A9B8, backBottom: 0x6D7384, frontTop: 0xFFFFFF, frontBottom: 0xE4E7EE)
    s.ink = 0x3B3F4B
    return s
}()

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

    let layout = Notebooks.fitting(size)
    let (back, front) = layout.books
    let book = layout.localPath, r = layout.local

    /// Vẽ một quyển: bóng đổ, thân kính chuyển màu, gáy sẫm, vệt sáng, viền sáng; quyển trước có lỗ gáy và dòng chữ.
    func drawBook(_ b: Notebooks.Book, top: UInt32, bottom: UInt32, lines: Bool) {
        ctx.saveGState()
        ctx.concatenate(b.transform)
        shadow(16, 36, color(style.shade, 0.40)) { fill(book, color(bottom)) }
        fill(book, top: color(top), bottom: color(bottom))
        clipped(book) {
            ctx.setFillColor(color(0x000000, 0.10))
            ctx.fill(CGRect(x: r.minX, y: r.minY, width: 58, height: r.height))
            ctx.setFillColor(color(0xFFFFFF, 0.35))
            ctx.fill(CGRect(x: r.minX + 58, y: r.minY, width: 4, height: r.height))
            if detailed {
                let shine = CGPath(roundedRect: CGRect(x: r.minX + 70, y: r.minY + 12, width: r.width - 84,
                                                       height: r.height * 0.32),
                                   cornerWidth: 48, cornerHeight: 48, transform: nil)
                fill(shine, top: color(0xFFFFFF, 0.5), bottom: color(0xFFFFFF, 0))
            }
        }
        if detailed {
            ctx.setFillColor(color(style.ink, 0.45))
            for i in 0..<4 {
                let cy = (CGFloat(i) - 1.5) * 108
                ctx.fillEllipse(in: CGRect(x: r.minX + 20, y: cy - 9, width: 18, height: 18))
            }
            if lines {
                ctx.setLineCap(.round)
                ctx.setLineWidth(26)
                ctx.setStrokeColor(color(style.ink, 0.92))
                for (y, w) in [(-92, 210), (-6, 248), (80, 160)] as [(CGFloat, CGFloat)] {
                    ctx.move(to: CGPoint(x: r.minX + 112, y: y))
                    ctx.addLine(to: CGPoint(x: r.minX + 112 + w, y: y))
                }
                ctx.strokePath()
            }
            rim(book, width: 5, top: 0.95, bottom: 0.35)
        }
        ctx.restoreGState()
    }

    drawBook(back, top: style.backTop, bottom: style.backBottom, lines: false)
    drawBook(front, top: style.frontTop, bottom: style.frontBottom, lines: true)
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
