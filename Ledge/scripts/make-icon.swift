#!/usr/bin/env swift
// Vẽ icon Ledge (hai quyển vở kính đè chéo nhau) bằng CoreGraphics, xuất Resources/AppIcon.icns
// và PNG các cỡ vào Resources/Icons/. Hình học khớp artboard "App icon" trên canvas thiết kế
// (hệ toạ độ 1024×1024, gốc trên-trái).
// Chạy: swift scripts/make-icon.swift
import AppKit
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let resources = root.appendingPathComponent("Resources")
let iconsDir = resources.appendingPathComponent("Icons")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
               colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func drawIcon(in ctx: CGContext, size: CGFloat) {
    ctx.saveGState()
    // Lật về toạ độ gốc trên-trái, đơn vị 1024.
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: size / 1024, y: -size / 1024)

    // Nền squircle sáng, có bóng đổ nhẹ.
    let plate = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x1B2A5A, 0.28))
    ctx.addPath(plate); ctx.setFillColor(color(0xE9EDF8)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(plate); ctx.clip()
    ctx.drawLinearGradient(gradient([(color(0xF7F9FF), 0), (color(0xD9E0F2), 1)]),
                           start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()
    ctx.addPath(plate); ctx.setStrokeColor(color(0xFFFFFF)); ctx.setLineWidth(3); ctx.strokePath()

    // Quyển phía sau: xanh, nghiêng 8°.
    ctx.saveGState()
    ctx.translateBy(x: 600, y: 430); ctx.rotate(by: 8 * .pi / 180); ctx.translateBy(x: -600, y: -430)
    let back = rounded(CGRect(x: 440, y: 230, width: 320, height: 410), 44)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: color(0x1B2A5A, 0.18))
    ctx.addPath(back); ctx.setFillColor(color(0x4A7DFF)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(back); ctx.clip()
    ctx.drawLinearGradient(gradient([(color(0x5AA2FF), 0), (color(0x3B5BFF), 1)]),
                           start: CGPoint(x: 440, y: 230), end: CGPoint(x: 760, y: 640), options: [])
    ctx.setFillColor(color(0x000000, 0.10)); ctx.fill(CGRect(x: 470, y: 230, width: 34, height: 410))
    // Vệt sáng kính phía trên.
    ctx.drawLinearGradient(gradient([(color(0xFFFFFF, 0.35), 0), (color(0xFFFFFF, 0), 1)]),
                           start: CGPoint(x: 600, y: 230), end: CGPoint(x: 600, y: 380), options: [])
    ctx.restoreGState()
    ctx.addPath(back); ctx.setStrokeColor(color(0xFFFFFF, 0.65)); ctx.setLineWidth(6); ctx.strokePath()
    ctx.restoreGState()

    // Quyển phía trước: kính mờ trắng, đổ bóng lên quyển sau.
    let front = rounded(CGRect(x: 282, y: 370, width: 340, height: 436), 46)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 8, height: 22), blur: 36, color: color(0x1B2A5A, 0.26))
    ctx.addPath(front); ctx.setFillColor(color(0xF4F6FC, 0.9)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(front); ctx.clip()
    ctx.drawLinearGradient(gradient([(color(0xFFFFFF, 0.95), 0), (color(0xEEF2FB, 0.82), 1)]),
                           start: CGPoint(x: 452, y: 370), end: CGPoint(x: 452, y: 806), options: [])
    ctx.restoreGState()
    ctx.addPath(front); ctx.setStrokeColor(color(0xFFFFFF)); ctx.setLineWidth(5); ctx.strokePath()

    // Gáy vở và các khoen.
    ctx.setLineCap(.round)
    ctx.setStrokeColor(color(0xC5CDE2)); ctx.setLineWidth(5)
    ctx.move(to: CGPoint(x: 330, y: 372)); ctx.addLine(to: CGPoint(x: 330, y: 804)); ctx.strokePath()
    ctx.setStrokeColor(color(0x7E8AA8)); ctx.setLineWidth(14)
    for y in stride(from: 440, through: 760, by: 80) {
        ctx.move(to: CGPoint(x: 262, y: y)); ctx.addLine(to: CGPoint(x: 318, y: y))
    }
    ctx.strokePath()

    // Ba dòng chữ.
    ctx.setStrokeColor(color(0x4C7BFF, 0.85)); ctx.setLineWidth(16)
    for (y, w) in [(470, 170), (540, 200), (610, 140)] as [(CGFloat, CGFloat)] {
        ctx.move(to: CGPoint(x: 380, y: y)); ctx.addLine(to: CGPoint(x: 380 + w, y: y))
    }
    ctx.strokePath()

    // Phản sáng mép trên quyển trước.
    ctx.setStrokeColor(color(0xFFFFFF, 0.9)); ctx.setLineWidth(8)
    ctx.move(to: CGPoint(x: 300, y: 392))
    ctx.addCurve(to: CGPoint(x: 600, y: 392), control1: CGPoint(x: 340, y: 378), control2: CGPoint(x: 500, y: 378))
    ctx.strokePath()
    ctx.restoreGState()
}

func png(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    drawIcon(in: gc.cgContext, size: CGFloat(size))
    gc.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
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
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try p.run(); p.waitUntilExit()
try? fm.removeItem(at: iconset)
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
