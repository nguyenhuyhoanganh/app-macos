import AppKit

/// Icon thanh menu: hình vuông bo tròn viền liền, một cục vuông bo tròn ở góc trên-trái
/// (vẽ bằng code, ảnh template). Tâm ở giữa khung 20×18.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            draw()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ledge"
        return image
    }()

    /// Khung 15 pt, viền 1,25 pt, hở 1,75 pt, cục 4,5 pt: mép ngoài khung và cục vuông rơi đúng điểm ảnh Retina.
    private static func draw() {
        let side: CGFloat = 15, line: CGFloat = 1.25, gap: CGFloat = 1.75, block: CGFloat = 4.5
        let radius: CGFloat = 4
        let frame = NSRect(x: 10 - side / 2, y: 9 - side / 2, width: side, height: side)
        NSColor.black.setFill()

        let border = NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius)
        border.append(NSBezierPath(roundedRect: frame.insetBy(dx: line, dy: line),
                                   xRadius: radius - line, yRadius: radius - line))
        border.windingRule = .evenOdd
        border.fill()

        NSBezierPath(roundedRect: NSRect(x: frame.minX + line + gap, y: frame.minY + line + gap,
                                         width: block, height: block), xRadius: 1.5, yRadius: 1.5).fill()
    }
}
