import AppKit

/// The Livewall mark for the menu bar: rings of dots spreading from a centre, a ripple made
/// of pixels. Drawn in code as a template image, so macOS tints it to suit the menu bar.
/// `scripts/make-icon.swift` draws the same mark on the app icon.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            draw(in: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Livewall"
        return image
    }()

    /// Rings of the mark in a 100-unit box: how many dots, how far from the centre, how big.
    /// Each ring starts straight up, so the mark mirrors both ways.
    private static let rings: [(count: Int, distance: CGFloat, radius: CGFloat)] = [
        (1, 0, 9), (6, 25, 6), (12, 42, 4.2),
    ]

    /// The 100-unit mark spans 16 pt, centred in the 18 pt square.
    private static func draw(in rect: NSRect) {
        let scale = 16 / 100.0
        NSColor.black.setFill()
        for ring in rings {
            for k in 0..<ring.count {
                let angle = CGFloat.pi / 2 + 2 * .pi * CGFloat(k) / CGFloat(ring.count)
                let x = rect.midX + ring.distance * cos(angle) * scale
                let y = rect.midY + ring.distance * sin(angle) * scale
                let r = ring.radius * scale
                NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)).fill()
            }
        }
    }
}
