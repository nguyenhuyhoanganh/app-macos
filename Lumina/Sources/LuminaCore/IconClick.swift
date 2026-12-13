import CoreGraphics
import Foundation

/// Phân biệt cú bấm icon để đóng với cú bấm để mở.
/// Một cú bấm vào icon khi popover đang mở đi qua hai bước: nhấn chuột làm popover tự đóng (bị coi là bấm
/// ra ngoài / mất focus), nhả chuột thì nút icon chạy, thấy popover đang đóng và mở lại — popover nháy
/// một cái thay vì đóng (lỗi đã gặp). Nhớ lần tự đóng để bước sau của cùng cú bấm không mở lại.
public struct IconClick {
    /// Hai bước của cùng một cú bấm cách nhau không quá chừng này (giây) và chừng này (pt).
    static let maxDelay: TimeInterval = 1
    static let maxDistance: CGFloat = 24

    private(set) var lastAutoClose: (time: TimeInterval, mouse: CGPoint)?

    public init() {}

    public mutating func popoverAutoClosed(at time: TimeInterval, mouse: CGPoint) {
        lastAutoClose = (time, mouse)
    }

    /// Nút icon vừa chạy khi popover đang đóng: có mở ra không? Mỗi lần tự đóng chỉ chặn một lần mở.
    public mutating func shouldOpen(at time: TimeInterval, mouse: CGPoint) -> Bool {
        defer { lastAutoClose = nil }
        guard let last = lastAutoClose else { return true }
        return time - last.time > Self.maxDelay
            || hypot(mouse.x - last.mouse.x, mouse.y - last.mouse.y) > Self.maxDistance
    }
}
