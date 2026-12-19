import CoreGraphics
import Foundation

/// Bước nhảy của phím độ sáng, như OSD của macOS (và BetterDisplay): 16 ô; Shift + Option: 1/4 ô (64 bước).
/// Giá trị lệch lưới thì làm tròn về ô gần nhất trước, nên mỗi lần bấm luôn đổi ít nhất nửa ô.
public enum BrightnessStep {
    public static let chiclets = 16
    public static let fineSteps = 64

    /// `stops`: nấc dừng thêm ngoài lưới (mốc 100% khi bật tăng sáng): bấm qua nó thì dừng ở nó trước.
    public static func next(_ value: Double, up: Bool, fine: Bool, stops: [Double] = []) -> Double {
        let n = Double(fine ? fineSteps : chiclets)
        let k = (value * n).rounded() + (up ? 1 : -1)
        let next = min(max(k / n, 0), 1)
        for stop in stops {
            if up, value < stop - 1e-6, next > stop + 1e-6 { return stop }
            if !up, value > stop + 1e-6, next < stop - 1e-6 { return stop }
        }
        return next
    }
}

/// Phím độ sáng đến dưới dạng sự kiện hệ thống NX_SYSDEFINED (NSEvent `.systemDefined`).
public enum MediaKey {
    public enum Brightness: Equatable, Sendable { case up, down }

    public struct Press: Equatable, Sendable {
        public let key: Brightness
        public let isDown: Bool
        public let isRepeat: Bool
        public init(key: Brightness, isDown: Bool, isRepeat: Bool) {
            self.key = key
            self.isDown = isDown
            self.isRepeat = isRepeat
        }
    }

    public enum Action: Equatable, Sendable {
        case adjust(fine: Bool)
        case passThrough
    }

    /// subtype 8 = NX_SUBTYPE_AUX_CONTROL_BUTTONS; data1 = mã phím << 16 | trạng thái << 8 | cờ lặp.
    /// Mã 2/3 = NX_KEYTYPE_BRIGHTNESS_UP/DOWN; trạng thái 0xA = nhấn, 0xB = nhả.
    public static func brightness(subtype: Int, data1: Int) -> Press? {
        guard subtype == 8 else { return nil }
        let key: Brightness
        switch (data1 & 0xFFFF_0000) >> 16 {
        case 2: key = .up
        case 3: key = .down
        default: return nil
        }
        return Press(key: key, isDown: (data1 & 0xFF00) >> 8 == 0xA, isRepeat: data1 & 0x1 == 1)
    }

    /// Phím bổ trợ giữ nguyên ý nghĩa của macOS: Shift + Option chỉnh mịn; Option (mở Cài đặt Màn hình),
    /// Command + F1 (bật/tắt phản chiếu) và Control để macOS xử lý.
    public static func action(shift: Bool, option: Bool, command: Bool, control: Bool) -> Action {
        if command || control { return .passThrough }
        if option { return shift ? .adjust(fine: true) : .passThrough }
        return .adjust(fine: false)
    }
}

/// Màn đang có con trỏ chuột (toạ độ toàn cục của CoreGraphics, gốc trên-trái như `CGDisplayBounds`).
public enum PointerDisplay {
    public static func display<ID>(at point: CGPoint, in frames: [(id: ID, frame: CGRect)]) -> ID? {
        if let hit = frames.first(where: { $0.frame.contains(point) }) { return hit.id }
        // Mép phải/dưới của CGRect không tính là "bên trong": lấy màn gần nhất.
        func distance(_ r: CGRect) -> CGFloat {
            hypot(max(r.minX - point.x, 0, point.x - r.maxX), max(r.minY - point.y, 0, point.y - r.maxY))
        }
        return frames.min { distance($0.frame) < distance($1.frame) }?.id
    }
}
