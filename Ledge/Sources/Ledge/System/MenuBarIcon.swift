import AppKit

/// Icon thanh menu: hình vuông viền liền, một cục vuông nhỏ ở góc trên-trái (vẽ bằng code, ảnh template).
/// Cùng hình với icon app trong `scripts/make-icon.swift`, tâm ở giữa khung 20×18.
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

    /// Khung 16 pt, viền 1 pt, hở 2 pt, cục 5 pt: mọi cạnh rơi đúng điểm ảnh trên màn Retina.
    private static func draw() {
        let side: CGFloat = 16, line: CGFloat = 1, gap: CGFloat = 2, block: CGFloat = 5
        let frame = NSRect(x: 10 - side / 2, y: 9 - side / 2, width: side, height: side)
        NSColor.black.setFill()

        let border = NSBezierPath(roundedRect: frame, xRadius: 4, yRadius: 4)
        border.append(NSBezierPath(roundedRect: frame.insetBy(dx: line, dy: line), xRadius: 3, yRadius: 3))
        border.windingRule = .evenOdd
        border.fill()

        NSBezierPath(roundedRect: NSRect(x: frame.minX + line + gap, y: frame.minY + line + gap,
                                         width: block, height: block), xRadius: 1.25, yRadius: 1.25).fill()
    }
}
