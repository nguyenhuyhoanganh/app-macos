import CoreGraphics
import Foundation

/// Nhận biết cử chỉ "lắc chuột": con trỏ đổi chiều nhiều lần trong thời gian ngắn,
/// mỗi đoạn đi đủ xa. Theo dõi riêng trục x và y; trục nào đạt ngưỡng trước thì tính.
public struct ShakeDetector: Sendable {
    public struct Parameters: Sendable, Equatable {
        /// Số lần đổi chiều cần có trong `window`.
        public var reversals: Int
        /// Quãng đường tối thiểu (pt) của một đoạn trước khi đổi chiều, để bỏ qua rung tay.
        public var minSegment: CGFloat
        /// Khung thời gian (giây) để đếm các lần đổi chiều.
        public var window: TimeInterval
    }

    /// Độ nhạy 1 (khó kích hoạt) … 5 (dễ kích hoạt).
    public static func parameters(sensitivity: Int) -> Parameters {
        switch min(max(sensitivity, 1), 5) {
        case 1: return Parameters(reversals: 5, minSegment: 55, window: 0.55)
        case 2: return Parameters(reversals: 4, minSegment: 45, window: 0.6)
        case 3: return Parameters(reversals: 4, minSegment: 34, window: 0.7)
        case 4: return Parameters(reversals: 3, minSegment: 26, window: 0.75)
        default: return Parameters(reversals: 3, minSegment: 18, window: 0.85)
        }
    }

    private struct Axis: Sendable {
        var direction = 0
        var travel: CGFloat = 0
        var reversals: [TimeInterval] = []

        mutating func add(_ delta: CGFloat, at t: TimeInterval, _ p: Parameters) -> Bool {
            reversals.removeAll { t - $0 > p.window }
            guard abs(delta) >= 0.5 else { return false }
            let dir = delta > 0 ? 1 : -1
            if direction == 0 || dir == direction {
                direction = dir
                travel += abs(delta)
            } else {
                if travel >= p.minSegment { reversals.append(t) } else { reversals.removeAll() }
                direction = dir
                travel = abs(delta)
            }
            return reversals.count >= p.reversals
        }
    }

    public var parameters: Parameters
    private var last: CGPoint?
    private var x = Axis()
    private var y = Axis()

    public init(sensitivity: Int = 3) {
        parameters = Self.parameters(sensitivity: sensitivity)
    }

    public mutating func reset() {
        last = nil
        x = Axis()
        y = Axis()
    }

    /// Thêm một vị trí con trỏ; trả về `true` đúng lúc nhận ra một cú lắc (rồi tự đặt lại).
    public mutating func add(_ point: CGPoint, at time: TimeInterval) -> Bool {
        defer { last = point }
        guard let last else { return false }
        let fx = x.add(point.x - last.x, at: time, parameters)
        let fy = y.add(point.y - last.y, at: time, parameters)
        if fx || fy {
            reset()
            self.last = nil
            return true
        }
        return false
    }
}
