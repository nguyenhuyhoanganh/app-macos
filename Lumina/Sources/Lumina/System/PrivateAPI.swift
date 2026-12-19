import CoreGraphics
import Foundation
import IOKit

/// Private API nạp bằng dlsym: thiếu hàm nào thì tính năng tương ứng tự ẩn, app không crash.
/// Danh sách hàm đối chiếu với imports của BetterDisplay 5.2.1 (REA inspect_macho).
enum PrivateAPI {
    typealias AVCreate = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    typealias AVI2C = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32
    typealias DSGet = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias DSSet = @convention(c) (CGDirectDisplayID, Float) -> Int32
    typealias DSCan = @convention(c) (CGDirectDisplayID) -> Bool
    typealias DSAutoEnabled = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Bool>) -> Int32
    typealias ConfigureEnabled = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

    private static let displayServicesPath = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"

    static let avServiceCreate: AVCreate? = symbol("IOAVServiceCreateWithService")
    static let avServiceWriteI2C: AVI2C? = symbol("IOAVServiceWriteI2C")
    static let avServiceReadI2C: AVI2C? = symbol("IOAVServiceReadI2C")

    static let displayServicesGetBrightness: DSGet? = symbol("DisplayServicesGetBrightness", in: displayServicesPath)
    static let displayServicesSetBrightness: DSSet? = symbol("DisplayServicesSetBrightness", in: displayServicesPath)
    static let displayServicesCanChangeBrightness: DSCan? = symbol("DisplayServicesCanChangeBrightness", in: displayServicesPath)
    /// "Tự động điều chỉnh độ sáng" (cảm biến ánh sáng môi trường). Kiểu (màn, &kết quả) → mã lỗi, 0 = ok.
    static let displayServicesAutoBrightnessEnabled: DSAutoEnabled? =
        symbol("DisplayServicesAmbientLightCompensationEnabled", in: displayServicesPath)

    /// Tắt/bật hẳn một màn trong một lần cấu hình (SkyLight), như gập MacBook.
    static let configureDisplayEnabled: ConfigureEnabled? = symbol("SLSConfigureDisplayEnabled")

    /// `nil` khi không đọc được (thiếu hàm hoặc màn không có cảm biến).
    static func isAutoBrightnessOn(_ id: CGDirectDisplayID) -> Bool? {
        guard let fn = displayServicesAutoBrightnessEnabled else { return nil }
        var on = false
        return fn(id, &on) == 0 ? on : nil
    }

    static var hasDDC: Bool { avServiceCreate != nil && avServiceWriteI2C != nil && avServiceReadI2C != nil }

    /// Đèn nền màn tích hợp (IORegistry, không phải API riêng): `user-accessible-max-nits` của nút `backlight`
    /// là mức SDR tối đa, của `backlight-override` là mức tối đa khi tăng sáng (đo trên MacBook Pro M5 Pro:
    /// 600 và 1000 nit). Số cố định 16.16, 4 byte little-endian.
    static let builtInMaxNits: (sdr: Double, extended: Double)? = {
        func nits(_ name: String) -> Double? {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching(name))
            guard service != 0 else { return nil }
            defer { IOObjectRelease(service) }
            guard let data = IORegistryEntryCreateCFProperty(service, "user-accessible-max-nits" as CFString,
                                                             kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data,
                  data.count >= 4 else { return nil }
            let raw = data.prefix(4).enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
            return raw > 0 ? Double(raw) / 65536 : nil
        }
        guard let sdr = nits("backlight"), let extended = nits("backlight-override"), extended > sdr else { return nil }
        return (sdr, extended)
    }()

    private static func symbol<T>(_ name: String, in path: String? = nil) -> T? {
        guard let handle = dlopen(path, RTLD_NOW), let ptr = dlsym(handle, name) else { return nil }
        return unsafeBitCast(ptr, to: T.self)
    }
}
