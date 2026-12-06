import AppKit

/// Glyph menu bar: hai quyển vở nghiêng chéo nhau (vẽ bằng code, ảnh template).
/// Cùng hình học với thiết kế trên canvas: viewBox 20×18, gốc trên-trái.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            draw(lineWidth: 1.4)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ledge"
        return image
    }()

    private static func rotated(_ rect: NSRect, radius: CGFloat, degrees: CGFloat, around c: NSPoint) -> NSBezierPath {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        var t = AffineTransform(translationByX: c.x, byY: c.y)
        t.rotate(byDegrees: degrees)
        t.translate(x: -c.x, y: -c.y)
        path.transform(using: t)
        return path
    }

    static func draw(lineWidth: CGFloat) {
        NSColor.black.setStroke()
        // Quyển phía sau: nghiêng sang phải.
        let back = rotated(NSRect(x: 8.6, y: 1.2, width: 8.6, height: 11.2), radius: 1.9, degrees: 14,
                           around: NSPoint(x: 12.9, y: 6.8))
        back.lineWidth = lineWidth
        back.lineJoinStyle = .round
        back.stroke()

        // Quyển phía trước: nghiêng sang trái, che phần quyển sau nằm dưới nó.
        let center = NSPoint(x: 7.4, y: 10.4)
        let front = rotated(NSRect(x: 3.1, y: 4.8, width: 8.6, height: 11.2), radius: 1.9, degrees: -12,
                            around: center)
        NSGraphicsContext.current?.compositingOperation = .clear
        front.fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver
        front.lineWidth = lineWidth
        front.lineJoinStyle = .round
        front.stroke()

        // Gáy vở và hai dòng chữ, xoay cùng quyển trước.
        var t = AffineTransform(translationByX: center.x, byY: center.y)
        t.rotate(byDegrees: -12)
        t.translate(x: -center.x, y: -center.y)
        let details = NSBezierPath()
        details.move(to: NSPoint(x: 5.3, y: 4.8)); details.line(to: NSPoint(x: 5.3, y: 16))
        details.move(to: NSPoint(x: 7.2, y: 8.6)); details.line(to: NSPoint(x: 10, y: 8.6))
        details.move(to: NSPoint(x: 7.2, y: 11.2)); details.line(to: NSPoint(x: 9.2, y: 11.2))
        details.transform(using: t)
        details.lineWidth = lineWidth * 0.8
        details.lineCapStyle = .round
        details.stroke()
    }
}
