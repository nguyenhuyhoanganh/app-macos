import AppKit
import ApplicationServices
import LuminaCore

/// Giữ phím độ sáng của bàn phím Apple (sự kiện hệ thống NX_SYSDEFINED) bằng event tap, như BetterDisplay
/// (`CGEventTapCreate` + `CGEventGetLocation`): phím chỉnh màn đang có con trỏ, kể cả màn ngoài qua DDC.
///
/// Event tap chủ động (nuốt được sự kiện) cần quyền Trợ năng — trên macOS 27 là "Override System Protections"
/// trong System & App Protection Override; quyền hẹp "Choose Apps" không đủ (đo: tạo tap thất bại).
/// Chưa có quyền thì phím vẫn về macOS như cũ. Lumina kiểm tra mỗi 2 giây: tạo tap ngay khi có quyền,
/// và nếu macOS tắt tap đang chạy (đổi quyền giữa chừng) thì bật lại hoặc tạo lại, không cần mở lại app.
@MainActor
final class BrightnessKeyService {
    /// (tăng?, bước mịn?, vị trí con trỏ lúc nhấn) → true nếu Lumina đã xử lý (nuốt phím).
    var onPress: ((Bool, Bool, CGPoint) -> Bool)?
    var onStatusChange: (() -> Void)?
    private(set) var isActive = false {
        didSet { if isActive != oldValue { onStatusChange?() } }
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var watch: Timer?
    private var enabled = false
    /// Phím Lumina đã nhận lúc nhấn: lúc nhả cũng nuốt, để macOS không nhận nửa sự kiện.
    private var swallowing: Set<MediaKey.Brightness> = []

    func setEnabled(_ on: Bool) {
        enabled = on
        if on { start() } else { stop() }
    }

    /// Thêm Lumina vào danh sách Trợ năng (hộp thoại của macOS) và mở đúng trang Cài đặt.
    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func start() {
        check()
        guard watch == nil else { return }
        watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.enabled else { return }
                self.check()
            }
        }
        watch?.tolerance = 0.5
    }

    /// Chưa có tap thì tạo; có rồi mà macOS đã tắt thì bật lại, không được thì bỏ để lần sau tạo lại.
    /// Đã gặp trên macOS 27: chốt quyền hẹp → macOS tắt tap của Lumina mà callback không nhận được gì,
    /// và cửa sổ cứ báo là đã có quyền.
    private func check() {
        if let tap {
            if CGEvent.tapIsEnabled(tap: tap) { isActive = true; return }
            CGEvent.tapEnable(tap: tap, enable: true)
            if CGEvent.tapIsEnabled(tap: tap) { isActive = true; return }
            teardown()
        }
        isActive = createTap()
    }

    private func stop() {
        watch?.invalidate()
        watch = nil
        teardown()
    }

    private func teardown() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        swallowing = []
        isActive = false
    }

    private func createTap() -> Bool {
        let mask = CGEventMask(1) << 14   // NX_SYSDEFINED: phím độ sáng, âm lượng, phát nhạc…
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: brightnessKeyTapCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    /// macOS tắt tap nếu callback chậm (hoặc khi nhập bảo mật): bật lại.
    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Một sự kiện từ tap (hoặc sự kiện giả trong bài test). true = nuốt, macOS không thấy.
    func handle(_ event: CGEvent) -> Bool {
        guard let ns = NSEvent(cgEvent: event), ns.type == .systemDefined,
              let press = MediaKey.brightness(subtype: Int(ns.subtype.rawValue), data1: ns.data1) else { return false }
        guard press.isDown else { return swallowing.remove(press.key) != nil }
        let flags = event.flags
        switch MediaKey.action(shift: flags.contains(.maskShift), option: flags.contains(.maskAlternate),
                               command: flags.contains(.maskCommand), control: flags.contains(.maskControl)) {
        case .passThrough:
            return false
        case .adjust(let fine):
            guard onPress?(press.key == .up, fine, event.location) == true else { return false }
            swallowing.insert(press.key)
            return true
        }
    }

    /// Tạo sự kiện phím độ sáng giống bàn phím thật (cho bài kiểm thử, không gửi vào hệ thống).
    static func syntheticEvent(up: Bool, down: Bool, at point: CGPoint, flags: NSEvent.ModifierFlags = []) -> CGEvent? {
        let data1 = (up ? 2 : 3) << 16 | (down ? 0xA : 0xB) << 8
        let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0,
                                       windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1)?.cgEvent
        event?.location = point
        event?.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
        return event
    }
}

private func brightnessKeyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                      userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let service = Unmanaged<BrightnessKeyService>.fromOpaque(userInfo).takeUnretainedValue()
    // Tap nằm trên run loop chính, nên callback chạy trên main thread.
    let swallow = MainActor.assumeIsolated { () -> Bool in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            service.reenable()
            return false
        }
        return service.handle(event)
    }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
