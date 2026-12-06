import CoreGraphics

/// Hít kệ vào mép màn hình và căn hàng với các kệ khác sau khi di chuyển; tính khung
/// khi kệ gắn mép thu vào (chỉ chừa một dải `peek`) và khi trượt ra lại.
public enum ShelfSnapping {
    public enum Edge: String, Codable, Sendable { case left, right }

    public static let threshold: CGFloat = 28
    public static let peek: CGFloat = 26
    /// Khoảng trong suốt quanh khối kính (bóng đổ) trong cửa sổ kệ.
    public static let inset: CGFloat = 22

    public struct Result: Equatable, Sendable {
        public var frame: CGRect
        public var edge: Edge?
    }

    /// `frame` là khung cửa sổ (đã gồm `inset`). Mép kính, không phải mép cửa sổ, được hít.
    public static func snap(_ frame: CGRect, visible: CGRect, others: [CGRect],
                            threshold: CGFloat = threshold, inset: CGFloat = inset) -> Result {
        var f = frame
        var edge: Edge?
        let glassLeft = f.minX + inset, glassRight = f.maxX - inset
        if abs(glassLeft - visible.minX) <= threshold || glassLeft < visible.minX {
            f.origin.x = visible.minX - inset
            edge = .left
        } else if abs(visible.maxX - glassRight) <= threshold || glassRight > visible.maxX {
            f.origin.x = visible.maxX - f.width + inset
            edge = .right
        }
        // Căn với kệ khác: mép trên, mép trái/phải, hoặc xếp ngay dưới.
        for o in others {
            if edge == nil {
                if abs(o.minX - f.minX) <= threshold { f.origin.x = o.minX }
                else if abs(o.maxX - f.maxX) <= threshold { f.origin.x = o.maxX - f.width }
            }
            if abs(o.maxY - f.maxY) <= threshold { f.origin.y = o.maxY - f.height }
            else if abs((o.minY + inset) - (f.maxY - inset)) <= threshold && horizontallyNear(o, f) {
                f.origin.y = o.minY - f.height + 2 * inset - 8   // xếp ngay dưới, cách 8 pt
            }
        }
        // Giữ trong màn hình theo chiều dọc.
        f.origin.y = min(max(f.minY, visible.minY - inset), visible.maxY - f.height + inset)
        return Result(frame: f, edge: edge)
    }

    private static func horizontallyNear(_ a: CGRect, _ b: CGRect) -> Bool {
        a.maxX > b.minX + 20 && b.maxX > a.minX + 20
    }

    /// Khung khi kệ gắn mép đã thu vào: chỉ chừa `peek` pt kính ló ra.
    public static func retracted(_ frame: CGRect, edge: Edge, visible: CGRect,
                                 peek: CGFloat = peek, inset: CGFloat = inset) -> CGRect {
        var f = frame
        switch edge {
        case .left: f.origin.x = visible.minX - f.width + inset + peek
        case .right: f.origin.x = visible.maxX - inset - peek
        }
        return f
    }

    /// Khung khi kệ gắn mép trượt ra đầy đủ.
    public static func revealed(_ frame: CGRect, edge: Edge, visible: CGRect, inset: CGFloat = inset) -> CGRect {
        var f = frame
        switch edge {
        case .left: f.origin.x = visible.minX - inset + 8
        case .right: f.origin.x = visible.maxX - f.width + inset - 8
        }
        return f
    }

    /// Mép gần nhất của màn hình (dùng khi kệ tự lùi sau lần thả đầu tiên).
    public static func nearestEdge(of frame: CGRect, in visible: CGRect) -> Edge {
        frame.midX < visible.midX ? .left : .right
    }
}
