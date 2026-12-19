import Foundation

/// Một thanh độ sáng gộp hai nấc, như "Combined brightness" của BetterDisplay:
/// từ 0 tới `dimmingPoint` là làm tối phần mềm (bảng gamma; đèn nền đứng ở mức thấp nhất),
/// từ `dimmingPoint` tới 1 là độ sáng phần cứng (DDC hoặc DisplayServices; phần mềm để nguyên 100%).
///
/// Thông số đo từ BetterDisplay 5.2.1 ngày 19/12/2026 (CLI `set -combinedBrightness=x`, đọc lại
/// `hardwareBrightness`/`softwareBrightness`; tên cài đặt trong app: `combinedDimmingPoint`,
/// `combinedMinHardwareBrightness`):
/// - màn DDC: điểm chia 0,5; phần cứng 0…1; phần mềm = 2 · giá trị;
/// - màn Apple: điểm chia 0,25; phần cứng thấp nhất 0,01 (0 là tắt đèn nền);
///   phần mềm = (4 · giá trị − 0,02) / 0,98 — chạm 0 ngay trên đáy thanh.
public struct CombinedBrightness: Equatable, Sendable {
    public var dimmingPoint: Double
    public var minHardware: Double
    public var softwareFloor: Double

    public init(dimmingPoint: Double, minHardware: Double, softwareFloor: Double) {
        self.dimmingPoint = dimmingPoint
        self.minHardware = minHardware
        self.softwareFloor = softwareFloor
    }

    public static let ddc = CombinedBrightness(dimmingPoint: 0.5, minHardware: 0, softwareFloor: 0)
    public static let apple = CombinedBrightness(dimmingPoint: 0.25, minHardware: 0.01, softwareFloor: 0.02)
    /// Màn không chỉnh được phần cứng: cả thanh là làm tối phần mềm, phần cứng coi như luôn 100%.
    public static let softwareOnly = CombinedBrightness(dimmingPoint: 1, minHardware: 1, softwareFloor: 0)

    public struct Parts: Equatable, Sendable {
        public var hardware: Double
        public var software: Double
        public init(hardware: Double, software: Double) {
            self.hardware = hardware
            self.software = software
        }
    }

    /// Tách giá trị thanh (0…1) thành mức phần cứng và mức làm tối phần mềm.
    public func split(_ value: Double) -> Parts {
        let v = Self.clamp(value)
        if v < dimmingPoint {
            let t = v / dimmingPoint
            return Parts(hardware: minHardware, software: Self.clamp((t - softwareFloor) / (1 - softwareFloor)))
        }
        guard dimmingPoint < 1 else { return Parts(hardware: 1, software: 1) }
        let t = (v - dimmingPoint) / (1 - dimmingPoint)
        return Parts(hardware: minHardware + t * (1 - minHardware), software: 1)
    }

    /// Ngược lại: giá trị thanh cho mức phần cứng + phần mềm đang có (vd đọc từ màn sau khi macOS đổi).
    /// Phần cứng thấp hơn mức tối thiểu của thanh (macOS kéo về 0) thì đứng ở điểm chia.
    public func value(hardware: Double, software: Double) -> Double {
        if software < 0.999 {
            guard software > 0 else { return 0 }
            return dimmingPoint * (softwareFloor + Self.clamp(software) * (1 - softwareFloor))
        }
        guard dimmingPoint < 1 else { return 1 }
        let t = (Self.clamp(hardware) - minHardware) / (1 - minHardware)
        return dimmingPoint + max(t, 0) * (1 - dimmingPoint)
    }

    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
}

/// Độ sáng thật (nit ước lượng) theo vị trí thanh gộp: nit của đèn nền × phần mềm^2,2
/// (bảng gamma nhân tín hiệu với `software`; màn hiển thị ánh sáng theo mũ ~2,2).
/// Có tăng sáng (`boost`) thì `value` là vị trí thanh 0…1 trên thanh đã kéo dài; không có thì là giá trị gộp.
public struct BrightnessModel: Equatable, Sendable {
    public var profile: NitsProfile
    public var scale: CombinedBrightness
    public var boost: BrightnessBoost?

    public init(profile: NitsProfile, scale: CombinedBrightness, boost: BrightnessBoost? = nil) {
        self.profile = profile
        self.scale = scale
        self.boost = boost
    }

    static let softwareGamma = 2.2

    public func nits(at value: Double) -> Double {
        let combined = boost?.combined(atPosition: value) ?? value
        if let boost, combined > 1 { return profile.nits(at: 1) * boost.factor(atCombined: combined) }
        let p = scale.split(combined)
        return profile.nits(at: p.hardware) * pow(p.software, Self.softwareGamma)
    }

    /// Giá trị thanh cho ra số nit này: đủ sáng thì chỉnh đèn nền, tối hơn đèn nền thấp nhất thì làm tối phần mềm,
    /// sáng hơn mức tối đa thường thì tăng sáng (nếu bật).
    public func value(forNits want: Double) -> Double {
        let top = profile.nits(at: 1)
        if let boost, want > top {
            return boost.position(forCombined: boost.combined(forFactor: want / top))
        }
        let combined: Double
        let base = profile.nits(at: scale.minHardware)
        if scale.dimmingPoint < 1, want >= base {
            combined = scale.value(hardware: max(profile.value(forNits: want), scale.minHardware), software: 1)
        } else {
            let software = pow(min(max(want / max(base, 0.001), 0), 1), 1 / Self.softwareGamma)
            combined = scale.value(hardware: scale.minHardware, software: software)
        }
        return boost?.position(forCombined: combined) ?? combined
    }

    public var maxNits: Double { profile.nits(at: 1) * (boost?.maxFactor ?? 1) }
}
