import CoreGraphics
import Foundation
import LuminaCore

/// Cách điều khiển độ sáng phần cứng của một màn.
enum BrightnessKind: Equatable {
    case system      // DisplayServices (màn tích hợp, Studio Display…)
    case hardware    // DDC/CI qua IOAVService
    case software    // không chỉnh được phần cứng: chỉ làm tối bằng bảng gamma

    /// Thanh gộp như BetterDisplay: nửa dưới (DDC) / một phần tư dưới (Apple) là làm tối phần mềm.
    var scale: CombinedBrightness {
        switch self {
        case .system: .apple
        case .hardware: .ddc
        case .software: .softwareOnly
        }
    }
}

struct BrightnessState: Equatable {
    var kind: BrightnessKind
    /// Đang bật tăng sáng vượt 100%: thanh kéo dài thêm một đoạn (mốc 100% ở `boost.neutralPosition`).
    var boost: BrightnessBoost?
    /// Vị trí thanh độ sáng 0…1 (thứ người dùng thấy và kéo).
    var value: Double
    /// Mức phần cứng 0…1 (DisplayServices/DDC), mức làm tối phần mềm 0…1 (1 = không làm tối)
    /// và hệ số tăng sáng (1 = không tăng).
    var hardware: Double
    var software: Double
    var factor: Double

    init(kind: BrightnessKind, boost: BrightnessBoost? = nil, hardware: Double, software: Double, factor: Double = 1) {
        self.kind = kind
        self.boost = boost
        self.hardware = hardware
        self.software = software
        let combined: Double
        if let boost, factor > 1.0005, software >= 0.999 {
            combined = boost.combined(forFactor: factor)
            self.factor = boost.factor(atCombined: combined)
        } else {
            combined = kind.scale.value(hardware: hardware, software: software)
            self.factor = 1
        }
        value = boost?.position(forCombined: combined) ?? combined
    }

    init(kind: BrightnessKind, boost: BrightnessBoost? = nil, value: Double) {
        let position = min(max(value, 0), 1)
        let combined = boost?.combined(atPosition: position) ?? position
        let parts = kind.scale.split(min(combined, 1))
        self.kind = kind
        self.boost = boost
        self.value = position
        hardware = parts.hardware
        software = parts.software
        factor = boost?.factor(atCombined: combined) ?? 1
    }

    var isDimmedInSoftware: Bool { software < 0.999 }
    var isBoosted: Bool { factor > 1.0005 }
    /// Mức bảng gamma: làm tối (< 1) hoặc tăng sáng (> 1).
    var gammaLevel: Double { isDimmedInSoftware ? software : factor }
    /// Phần trăm hiện cho người dùng (100% = sáng nhất bình thường, hơn nữa là tăng sáng) tại vị trí `position`.
    func percent(at position: Double? = nil) -> Int {
        let p = position ?? value
        return Int(((boost?.combined(atPosition: p) ?? p) * 100).rounded())
    }
}

/// Đọc/ghi độ sáng cho mọi loại màn.
@MainActor
final class BrightnessService {
    private(set) var ddc: [CGDirectDisplayID: DDCChannel] = [:]
    private var ddcMax: [CGDirectDisplayID: UInt16] = [:]
    /// Mức DDC đã gửi gần nhất: trong đoạn làm tối phần mềm đèn nền đứng yên, không gửi lại.
    private var ddcSent: [CGDirectDisplayID: UInt16] = [:]
    /// Mức bảng gamma đang áp: < 1 làm tối, > 1 tăng sáng (cùng lớp EDR), 1 = để nguyên.
    private var gammaLevel: [CGDirectDisplayID: Double] = [:]
    /// Bảng gamma gốc của màn (đường cong hiệu chỉnh của hồ sơ màu), chụp trước lần đổi đầu tiên.
    private var baseTable: [CGDirectDisplayID: [[CGGammaValue]]] = [:]
    /// Tăng sáng vượt 100% của từng màn (AppState đặt theo cài đặt + khả năng EDR của màn).
    var boost: [CGDirectDisplayID: BrightnessBoost] = [:]
    let edr = EDRBooster()

    func rescan(_ displays: [DisplaySnapshot]) {
        ddc = DDCDiscovery.channels(for: displays)
        ddcMax = ddcMax.filter { ddc[$0.key] != nil }
        ddcSent = ddcSent.filter { ddc[$0.key] != nil }
        let ids = Set(displays.map(\.id))
        gammaLevel = gammaLevel.filter { ids.contains($0.key) }   // màn rút ra cắm lại: gamma đã về gốc
        baseTable = baseTable.filter { ids.contains($0.key) }
        edr.prune(ids)
    }

    /// macOS trả bảng gamma về gốc khi đổi cấu hình màn hoặc ngủ dậy: áp lại lớp làm tối / tăng sáng đang có.
    func reapplyGamma() {
        for (id, level) in gammaLevel where abs(level - 1) > 0.0005 { applyGamma(level, to: id) }
        edr.refresh()
    }

    func kind(for d: DisplaySnapshot) -> BrightnessKind {
        if let can = PrivateAPI.displayServicesCanChangeBrightness, can(d.id) { return .system }
        if ddc[d.id] != nil { return .hardware }
        return .software
    }

    /// Đọc độ sáng hiện tại. Với DDC, nếu màn không trả lời thì chuyển sang làm tối phần mềm.
    func read(_ d: DisplaySnapshot) async -> BrightnessState {
        let level = gammaLevel[d.id] ?? 1
        let software = min(level, 1), factor = max(level, 1)
        switch kind(for: d) {
        case .system:
            return BrightnessState(kind: .system, boost: boost[d.id], hardware: systemBrightness(d.id) ?? 1,
                                   software: software, factor: factor)
        case .hardware:
            if let reply = await ddc[d.id]?.read(DDCPacket.VCP.brightness.rawValue) {
                ddcMax[d.id] = reply.maximum
                ddcSent[d.id] = reply.current
                return BrightnessState(kind: .hardware, boost: boost[d.id],
                                       hardware: Double(reply.current) / Double(max(reply.maximum, 1)),
                                       software: software, factor: factor)
            }
            // Màn đã từng trả lời: lần này là lỗi I2C tạm (đã gặp trên Kuycon P27G). Giữ kênh DDC và mức đã biết;
            // bỏ kênh thì mọi lệnh ghi sau đó (kể cả trả độ sáng cũ) đều mất.
            if let raw = ddcSent[d.id], ddc[d.id] != nil {
                return BrightnessState(kind: .hardware, boost: boost[d.id],
                                       hardware: Double(raw) / Double(max(ddcMax[d.id] ?? 100, 1)),
                                       software: software, factor: factor)
            }
            ddc[d.id] = nil   // chưa bao giờ trả lời: màn không hỗ trợ DDC, làm tối bằng phần mềm
            return BrightnessState(kind: .software, boost: boost[d.id], hardware: 1, software: software, factor: factor)
        case .software:
            return BrightnessState(kind: .software, boost: boost[d.id], hardware: 1, software: software, factor: factor)
        }
    }

    /// Độ sáng phần cứng của màn Apple (DisplayServices đọc rất nhẹ, gọi thường xuyên được).
    func systemBrightness(_ id: CGDirectDisplayID) -> Double? {
        guard let get = PrivateAPI.displayServicesGetBrightness else { return nil }
        var v: Float = 0
        return get(id, &v) == 0 ? Double(v) : nil
    }

    /// Đặt vị trí thanh: tách thành phần cứng + bảng gamma (làm tối hoặc tăng sáng) rồi áp cả hai.
    @discardableResult
    func set(_ value: Double, for d: DisplaySnapshot, kind: BrightnessKind) -> BrightnessState {
        let state = BrightnessState(kind: kind, boost: boost[d.id], value: value)
        switch kind {
        case .system:
            _ = PrivateAPI.displayServicesSetBrightness?(d.id, Float(state.hardware))
        case .hardware:
            let maximum = ddcMax[d.id] ?? 100
            let raw = UInt16((state.hardware * Double(maximum)).rounded())
            if ddcSent[d.id] != raw {
                ddcSent[d.id] = raw
                ddc[d.id]?.write(DDCPacket.VCP.brightness.rawValue, value: raw)
            }
        case .software:
            break
        }
        setGamma(state.gammaLevel, for: d.id)
        return state
    }

    /// Bỏ làm tối / tăng sáng (macOS vừa tự đổi độ sáng phần cứng, vd phím độ sáng khi Lumina không giữ phím).
    func clearGammaAdjustment(_ id: CGDirectDisplayID) { setGamma(1, for: id) }

    private func setGamma(_ level: Double, for id: CGDirectDisplayID) {
        let old = gammaLevel[id] ?? 1
        guard abs(old - level) > 0.0005 || (abs(level - 1) > 0.0005 && baseTable[id] == nil) else { return }
        gammaLevel[id] = level
        // Tăng sáng: bật lớp EDR trước, để giá trị > 1 của bảng gamma có chỗ (đèn nền được lên quá SDR).
        edr.set(level > 1.0005 ? level : nil, on: id)
        applyGamma(level, to: id)
    }

    /// Nhân bảng gốc của màn với `level`: < 1 làm tối (0 = đen hẳn, như BetterDisplay), > 1 tăng sáng.
    private func applyGamma(_ level: Double, to id: CGDirectDisplayID) {
        if abs(level - 1) <= 0.0005 {
            guard baseTable.removeValue(forKey: id) != nil else { return }
            CGDisplayRestoreColorSyncSettings()   // khôi phục mọi màn → áp lại các màn khác đang đổi
            for (other, l) in gammaLevel where other != id && abs(l - 1) > 0.0005 { applyGamma(l, to: other) }
            return
        }
        if baseTable[id] == nil { baseTable[id] = Self.currentTable(id) }
        guard let base = baseTable[id], base.count == 3 else { return }
        let s = CGGammaValue(level)
        let r = base[0].map { $0 * s }, g = base[1].map { $0 * s }, b = base[2].map { $0 * s }
        CGSetDisplayTransferByTable(id, UInt32(r.count), r, g, b)
    }

    /// Bảng gốc để nhân. Bảng đang có mà trắng không lên tới ~1 thì là một app khác đang làm tối
    /// (đã gặp: BetterDisplay đồng bộ nhóm áp lớp làm tối của nó) — nhân tiếp lên đó sẽ tối chồng tối,
    /// nên khi ấy dùng đường thẳng chuẩn.
    private static func currentTable(_ id: CGDirectDisplayID) -> [[CGGammaValue]] {
        let identity = (0..<256).map { CGGammaValue($0) / 255 }
        let capacity = UInt32(max(CGDisplayGammaTableCapacity(id), 2))
        var r = [CGGammaValue](repeating: 0, count: Int(capacity)), g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &count) == .success, count >= 2,
              max(r[Int(count) - 1], g[Int(count) - 1], b[Int(count) - 1]) >= 0.97 else {
            return [identity, identity, identity]
        }
        return [Array(r.prefix(Int(count))), Array(g.prefix(Int(count))), Array(b.prefix(Int(count)))]
    }

    /// Đọc/ghi một mã DDC/CI bất kỳ (vd độ lợi R/G/B 0x16/0x18/0x1A).
    func readVCP(_ code: UInt8, on d: DisplaySnapshot) async -> DDCPacket.Reply? {
        await ddc[d.id]?.read(code)
    }

    func writeVCP(_ code: UInt8, value: UInt16, on d: DisplaySnapshot) {
        ddc[d.id]?.write(code, value: value)
    }

    /// Trả màu về mặc định khi thoát app.
    func restoreGamma() {
        if !baseTable.isEmpty { CGDisplayRestoreColorSyncSettings() }
        baseTable = [:]
        gammaLevel = [:]
        edr.removeAll()
    }
}
