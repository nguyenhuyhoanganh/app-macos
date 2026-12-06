import CoreGraphics

/// Chọn chỗ đặt một kệ mới trên màn hình (toạ độ AppKit: gốc ở góc dưới-trái).
public enum ShelfPlacement {
    public enum Mode: String, Sendable, CaseIterable {
        case nearCursor
        case rightEdge
    }

    public static let margin: CGFloat = 16
    /// Khoảng cách từ con trỏ tới mép kệ, để kệ không nằm ngay dưới chuột.
    public static let cursorGap: CGFloat = 36
    public static let cascadeStep: CGFloat = 28

    public static func frame(size: CGSize, cursor: CGPoint, visible: CGRect, mode: Mode,
                             occupied: [CGRect]) -> CGRect {
        var origin: CGPoint
        switch mode {
        case .nearCursor:
            // Bên phải con trỏ, đỉnh kệ cao hơn con trỏ một chút; hết chỗ thì lật sang trái.
            var x = cursor.x + cursorGap
            if x + size.width > visible.maxX - margin { x = cursor.x - cursorGap - size.width }
            origin = CGPoint(x: x, y: cursor.y + 60 - size.height)
        case .rightEdge:
            origin = CGPoint(x: visible.maxX - margin - size.width, y: visible.midY - size.height / 2)
        }
        var rect = clamp(CGRect(origin: origin, size: size), in: visible)
        // Tránh đè đúng chỗ một kệ đang mở: dịch dần xuống dưới (và sang trái khi chạm đáy).
        var attempts = 0
        while occupied.contains(where: { abs($0.minX - rect.minX) < 8 && abs($0.maxY - rect.maxY) < 8 }),
              attempts < 20 {
            attempts += 1
            rect.origin.y -= cascadeStep
            if rect.minY < visible.minY + margin {
                rect.origin.y = visible.maxY - margin - size.height
                rect.origin.x -= cascadeStep
            }
            rect = clamp(rect, in: visible)
        }
        return rect
    }

    public static func clamp(_ rect: CGRect, in visible: CGRect) -> CGRect {
        var r = rect
        r.origin.x = min(max(r.minX, visible.minX + margin), visible.maxX - margin - r.width)
        r.origin.y = min(max(r.minY, visible.minY + margin), visible.maxY - margin - r.height)
        return r
    }
}
