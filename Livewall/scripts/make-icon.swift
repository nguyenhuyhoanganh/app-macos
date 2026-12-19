// Draws the 1024pt app icon: a graphite tile with the Livewall mark, rings of dots spreading
// from a centre like a ripple, each dot coloured by its place on a colour wheel. The menu bar icon (Sources/Livewall/Views/MenuBarIcon.swift)
// is the same mark. Run through scripts/make-icon.sh, which builds the .icns.
import AppKit

let size = 1024
let outputPath = CommandLine.arguments[1]

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
        green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255,
        alpha: alpha
    )
}

/// Straight sides with superellipse corners, like Apple's continuous-corner icon shape.
func squircle(center c: CGPoint, half a: CGFloat, radius r: CGFloat, exponent n: CGFloat = 3, steps: Int = 64) -> NSBezierPath {
    let path = NSBezierPath()
    let corners: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(1, 1, 0, 90), (-1, 1, 90, 180), (-1, -1, 180, 270), (1, -1, 270, 360)]
    for (sx, sy, t0, t1) in corners {
        let ox = c.x + sx * (a - r)
        let oy = c.y + sy * (a - r)
        for i in 0...steps {
            let t = (t0 + (t1 - t0) * CGFloat(i) / CGFloat(steps)) * .pi / 180
            let point = CGPoint(
                x: ox + r * copysign(pow(abs(cos(t)), 2 / n), cos(t)),
                y: oy + r * copysign(pow(abs(sin(t)), 2 / n), sin(t))
            )
            if path.isEmpty { path.move(to: point) } else { path.line(to: point) }
        }
    }
    path.close()
    return path
}

func shadow(alpha: CGFloat, blur: CGFloat, y: CGFloat) -> NSShadow {
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(alpha)
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: y)
    return shadow
}

let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

// The 824pt body of Apple's icon grid, with a soft shadow under it.
let body = squircle(center: CGPoint(x: 512, y: 512), half: 412, radius: 280)
NSGraphicsContext.saveGraphicsState()
shadow(alpha: 0.32, blur: 28, y: -12).set()
rgb(0x141416).setFill()
body.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
body.addClip()
NSGradient(starting: rgb(0x3c3c42), ending: rgb(0x141416))!.draw(in: body.bounds, angle: -90)
NSGradient(starting: rgb(0xffffff, 0.08), ending: rgb(0xffffff, 0))!
    .draw(in: CGRect(x: 100, y: 512, width: 824, height: 412), angle: -90)

// The mark, 560pt across: one dot in the middle, six around it, twelve further out,
// each ring starting straight up. Same rings as MenuBarIcon, in a 100-unit box.
let rings: [(count: Int, distance: CGFloat, radius: CGFloat)] = [(1, 0, 9), (6, 25, 6), (12, 42, 4.2)]
let markRect = CGRect(x: 512 - 280, y: 512 - 280, width: 560, height: 560)
let scale = markRect.width / 100

// White in the middle; around it each dot takes the hue of its angle, red straight up and
// turning anticlockwise, softer on the inner ring. One soft shadow under the whole mark.
let context = NSGraphicsContext.current!.cgContext
NSGraphicsContext.saveGraphicsState()
let markShadow = NSShadow()
markShadow.shadowColor = rgb(0x000000, 0.5)
markShadow.shadowBlurRadius = 20
markShadow.shadowOffset = NSSize(width: 0, height: -8)
markShadow.set()
context.beginTransparencyLayer(auxiliaryInfo: nil)
for (index, ring) in rings.enumerated() {
    for k in 0..<ring.count {
        let angle = CGFloat.pi / 2 + 2 * .pi * CGFloat(k) / CGFloat(ring.count)
        let x = markRect.midX + ring.distance * cos(angle) * scale
        let y = markRect.midY + ring.distance * sin(angle) * scale
        let r = ring.radius * scale
        let hue = CGFloat(k) / CGFloat(ring.count)
        let color = index == 0 ? NSColor.white : NSColor(hue: hue, saturation: index == 1 ? 0.5 : 0.72, brightness: 1, alpha: 1)
        color.usingColorSpace(.sRGB)!.setFill()
        NSBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)).fill()
    }
}
context.endTransparencyLayer()
NSGraphicsContext.restoreGraphicsState()

// A thin bright rim just inside the edge.
body.lineWidth = 8
rgb(0xffffff, 0.14).setStroke()
body.stroke()
NSGraphicsContext.restoreGraphicsState()

try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outputPath))
