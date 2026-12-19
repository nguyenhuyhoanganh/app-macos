import AppKit
import Metal
import QuartzCore

/// Giữ chế độ EDR bật trên một màn để tăng sáng vượt 100%: một ô Metal 1×1 điểm vẽ giá trị > 1 (không gian
/// extended linear). Có nội dung EDR trên màn thì macOS mới cho đèn nền lên quá mức SDR, và bảng gamma > 1
/// mới thật sự sáng hơn thay vì bị cắt ở trắng. Cách này BetterDisplay gọi là software XDR/HDR upscaling.
///
/// Đo trên MacBook Pro M5 Pro (IOMFBBrightnessLevel): 210 nit → bật ô EDR → đèn nền lên tới 1600 nit,
/// macOS tự bù để nội dung thường trông như cũ; bảng gamma ×1,5 mới là bước làm sáng nội dung thường.
///
/// Ô đặt ở góc dưới bên trái — trên MacBook góc màn bo tròn che mất; trên màn ngoài là một chấm sáng 1 điểm.
@MainActor
final class EDRBooster {
    private struct Spot {
        let window: NSWindow
        let layer: CAMetalLayer
        let queue: MTLCommandQueue
    }

    private var spots: [CGDirectDisplayID: Spot] = [:]
    private var levels: [CGDirectDisplayID: Double] = [:]
    private var keepAlive: Timer?

    var active: Set<CGDirectDisplayID> { Set(spots.keys) }

    /// `level` > 1: bật (hoặc cập nhật) ô EDR trên màn; nil: tắt.
    func set(_ level: Double?, on id: CGDirectDisplayID) {
        guard let level, level > 1 else { remove(id); return }
        levels[id] = level
        if spots[id] == nil { spots[id] = makeSpot(on: id) }
        draw(id)
        if keepAlive == nil {
            keepAlive = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            keepAlive?.tolerance = 0.5
        }
    }

    /// Sau khi đổi cấu hình màn: đặt lại chỗ và vẽ lại.
    func refresh() {
        for id in spots.keys {
            if let frame = Self.frame(on: id) { spots[id]?.window.setFrame(frame, display: false) }
            draw(id)
        }
    }

    func prune(_ ids: Set<CGDirectDisplayID>) {
        for id in spots.keys where !ids.contains(id) { remove(id) }
    }

    func removeAll() {
        for id in spots.keys { remove(id) }
    }

    private func remove(_ id: CGDirectDisplayID) {
        spots.removeValue(forKey: id)?.window.orderOut(nil)
        levels[id] = nil
        if spots.isEmpty {
            keepAlive?.invalidate()
            keepAlive = nil
        }
    }

    private static func screen(_ id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
    }

    private static func frame(on id: CGDirectDisplayID) -> NSRect? {
        screen(id).map { NSRect(x: $0.frame.minX, y: $0.frame.minY, width: 1, height: 1) }
    }

    private func makeSpot(on id: CGDirectDisplayID) -> Spot? {
        guard let frame = Self.frame(on: id),
              let device = CGDirectDisplayCopyCurrentMetalDevice(id) ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver   // trên cả app toàn màn hình: ô bị che thì macOS thôi giữ EDR
        window.ignoresMouseEvents = true
        window.isOpaque = false
        window.hasShadow = false
        window.backgroundColor = .clear
        window.sharingType = .none
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .rgba16Float
        layer.wantsExtendedDynamicRangeContent = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        layer.isOpaque = false
        layer.drawableSize = CGSize(width: 2, height: 2)
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer = layer
        layer.frame = view.bounds
        window.contentView = view
        window.orderFrontRegardless()
        return Spot(window: window, layer: layer, queue: queue)
    }

    private func draw(_ id: CGDirectDisplayID) {
        guard let spot = spots[id], let level = levels[id], let drawable = spot.layer.nextDrawable(),
              let buffer = spot.queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: level, green: level, blue: level, alpha: 1)
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}
