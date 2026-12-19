import Foundation

/// Tăng sáng vượt 100% trên màn XDR/HDR (như "Brightness Upscaling" của BetterDisplay): một lớp EDR nhỏ
/// bật chế độ EDR cho màn (đèn nền được phép lên quá mức SDR), rồi bảng gamma nhân tín hiệu lên `factor` > 1.
///
/// Thanh gộp kéo dài thêm một đoạn trên 100%, nối tiếp cùng độ dốc của đoạn phần cứng (theo thang cảm nhận
/// mũ 2,2): `factor = (1 + (giá trị − 1) · độ dốc)^2,2`. Vì vậy mốc 100% không rơi đúng một ô của OSD,
/// nên phím độ sáng có thêm một nấc dừng ở đó (BetterDisplay: "Insert intermediate keyboard/OSD step at
/// neutral 100%").
public struct BrightnessBoost: Equatable, Sendable {
    public var maxFactor: Double
    public var scale: CombinedBrightness

    public init(maxFactor: Double, scale: CombinedBrightness) {
        self.maxFactor = max(maxFactor, 1)
        self.scale = scale
    }

    static let gamma = 2.2

    /// Phần cứng đổi bao nhiêu trên một đơn vị thanh gộp ở đoạn trên điểm chia.
    var slope: Double {
        scale.dimmingPoint < 1 ? (1 - scale.minHardware) / (1 - scale.dimmingPoint) : 1
    }

    /// Thanh gộp chạy từ 0 tới `extent`; 1 là 100% (sáng nhất bình thường).
    public var extent: Double { 1 + (pow(maxFactor, 1 / Self.gamma) - 1) / slope }

    /// Vị trí của mốc 100% trên thanh 0…1.
    public var neutralPosition: Double { 1 / extent }

    public func factor(atCombined value: Double) -> Double {
        guard value > 1 else { return 1 }
        return min(pow(1 + (value - 1) * slope, Self.gamma), maxFactor)
    }

    public func combined(forFactor factor: Double) -> Double {
        guard factor > 1 else { return 1 }
        return 1 + (pow(min(factor, maxFactor), 1 / Self.gamma) - 1) / slope
    }

    /// Vị trí thanh 0…1 ↔ giá trị gộp 0…`extent`.
    public func combined(atPosition position: Double) -> Double { min(max(position, 0), 1) * extent }
    public func position(forCombined value: Double) -> Double { min(max(value / extent, 0), 1) }
}

/// Khôi phục mức bảng gamma (làm tối < 1, tăng sáng > 1) của lần chạy trước, như tuỳ chọn "Restore combined
/// brightness and software adjustments" của BetterDisplay. Chỉ áp lại khi phần cứng vẫn đứng đúng chỗ của
/// đoạn đó (đáy cho làm tối, đỉnh cho tăng sáng); macOS hay người dùng đã đổi phần cứng thì phần cứng thắng.
/// Không khôi phục đen hẳn (BetterDisplay mặc định cũng không: `allowRestoreFullDimming` tắt).
public enum SavedBrightness {
    public static let minimumRestored = 0.05

    public static func restore(saved: Double, hardware: Double, scale: CombinedBrightness, boostAvailable: Bool) -> Double? {
        if saved < 0.999 {
            let atBottom = scale.dimmingPoint >= 1 || hardware <= scale.minHardware + 0.003
            return atBottom ? max(saved, minimumRestored) : nil
        }
        if saved > 1.001 {
            return boostAvailable && hardware >= 0.997 ? saved : nil
        }
        return nil
    }
}
