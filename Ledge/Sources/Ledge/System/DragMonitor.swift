import AppKit
import LedgeCore

/// Theo dõi thao tác kéo toàn hệ thống với chi phí tối thiểu khi chạy nền.
///
/// Cùng cơ chế với các app shelf khác (global monitor `leftMouseDragged` + `changeCount` của
/// drag pasteboard), nhưng thu gọn để gần như không đánh thức process:
/// - Lúc rảnh chỉ có MỘT monitor (`leftMouseDragged`). Click thường không đánh thức app.
/// - Monitor `leftMouseUp` (và `flagsChanged` khi bật mở kệ bằng phím bổ trợ) chỉ được gắn
///   trong lúc đang có một cú kéo, rồi gỡ ngay.
/// - Đầu mỗi cú kéo, dò drag pasteboard vài lần (giới hạn số lần và quãng đường). Không thấy
///   nội dung kéo-thả (bôi chữ, kéo cửa sổ…) thì gỡ monitor kéo cho tới khi nhả chuột.
/// - Kéo từ app nằm trong danh sách bỏ qua: không làm gì tới khi nhả chuột.
/// - Đang kéo file mà không cần lắc / phím bổ trợ thì cũng gỡ monitor kéo: chỉ cần biết lúc nhả chuột.
/// Sự kiện chuột toàn cục không cần quyền Accessibility.
@MainActor
final class DragMonitor {
    /// Người dùng muốn mở kệ (lắc chuột hoặc giữ phím bổ trợ) tại điểm này.
    var onTrigger: (NSPoint) -> Void = { _ in }
    var onDraggingChanged: (Bool) -> Void = { _ in }
    /// Có cần theo dõi cú kéo không (lắc/phím bổ trợ/notch bật, hoặc có kệ đang mở cần Instant Actions).
    var wantsTracking: () -> Bool = { true }

    static let maxProbes = 16
    static let probeDistance: CGFloat = 64

    private enum Phase {
        case idle
        case probing(start: NSPoint, probes: Int)
        case content
        case ignoring
    }

    private let pasteboard = NSPasteboard(name: .drag)
    private var baselineChangeCount: Int
    private var draggedMonitor: Any?
    private var upMonitor: Any?
    private var flagsMonitor: Any?
    private var phase: Phase = .idle
    private var detector = ShakeDetector()
    private var firedThisDrag = false
    private var lastPoint = NSPoint.zero

    /// Số sự kiện chuột đã xử lý và số lần dò pasteboard (để đo chi phí).
    private(set) var stats = (events: 0, probes: 0)

    init() {
        baselineChangeCount = pasteboard.changeCount
    }

    func start() { installDragged() }

    func stop() {
        removeDragged()
        removeUp()
        removeFlags()
        phase = .idle
    }

    // MARK: Monitors

    private func installDragged() {
        guard draggedMonitor == nil else { return }
        draggedMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
            MainActor.assumeIsolated { self?.dragged(event) }
        }
    }

    private func removeDragged() {
        if let m = draggedMonitor { NSEvent.removeMonitor(m) }
        draggedMonitor = nil
    }

    private func installUp() {
        guard upMonitor == nil else { return }
        upMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseUp() }
        }
    }

    private func removeUp() {
        if let m = upMonitor { NSEvent.removeMonitor(m) }
        upMonitor = nil
    }

    private func installFlags() {
        guard flagsMonitor == nil else { return }
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated { self?.flagsChanged(event.modifierFlags) }
        }
    }

    private func removeFlags() {
        if let m = flagsMonitor { NSEvent.removeMonitor(m) }
        flagsMonitor = nil
    }

    // MARK: Xử lý sự kiện

    private func dragged(_ event: NSEvent) {
        stats.events += 1
        // Với sự kiện toàn cục (không thuộc cửa sổ nào), locationInWindow là toạ độ màn hình.
        let point = event.locationInWindow
        lastPoint = point
        switch phase {
        case .idle:
            installUp()
            let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
            guard wantsTracking(), !Prefs.ignoredBundleIDs.contains(source) else {
                phase = .ignoring
                removeDragged()
                return
            }
            phase = .probing(start: point, probes: 0)
            probe(at: point, flags: event.modifierFlags)
        case .probing:
            probe(at: point, flags: event.modifierFlags)
        case .content:
            guard !firedThisDrag else { return }
            if let flag = Prefs.modifier.flag, event.modifierFlags.contains(flag) {
                fire(at: point)
            } else if Prefs.isShakeEnabled, detector.add(point, at: event.timestamp) {
                fire(at: point)
            }
        case .ignoring:
            break
        }
    }

    private func probe(at point: NSPoint, flags: NSEvent.ModifierFlags) {
        guard case let .probing(start, probes) = phase else { return }
        stats.probes += 1
        if pasteboard.changeCount != baselineChangeCount {
            phase = .content
            detector = ShakeDetector(sensitivity: Prefs.sensitivity)
            firedThisDrag = false
            onDraggingChanged(true)
            if Prefs.modifier != .none {
                installFlags()
                if let flag = Prefs.modifier.flag, flags.contains(flag) { fire(at: point); return }
            }
            if !Prefs.isShakeEnabled && Prefs.modifier == .none { removeDragged() }
            return
        }
        if probes + 1 >= Self.maxProbes || hypot(point.x - start.x, point.y - start.y) > Self.probeDistance {
            phase = .ignoring
            removeDragged()
        } else {
            phase = .probing(start: start, probes: probes + 1)
        }
    }

    private func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        guard case .content = phase, !firedThisDrag, let flag = Prefs.modifier.flag, flags.contains(flag) else { return }
        fire(at: NSEvent.mouseLocation)
    }

    private func fire(at point: NSPoint) {
        firedThisDrag = true
        removeDragged() // một kệ cho mỗi cú kéo là đủ
        removeFlags()
        onTrigger(point)
    }

    private func mouseUp() {
        if case .content = phase { onDraggingChanged(false) }
        phase = .idle
        removeUp()
        removeFlags()
        installDragged()
        // Mốc cho cú kéo sau: mọi cú kéo mới đều tăng changeCount, kể cả khi nó bắt đầu
        // trước sự kiện kéo đầu tiên mà Ledge nhận được.
        baselineChangeCount = pasteboard.changeCount
    }
}
