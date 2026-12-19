import AppKit
import LuminaCore
import SwiftUI

@MainActor @Observable
final class OSDContent {
    var value = 0.0
    var percent = 0
    var title = ""
    var dimmed = false
    var boosted = false
}

/// Bảng độ sáng hiện lên khi bấm phím độ sáng, trên đúng màn vừa chỉnh (góc trên bên phải, dưới menu bar,
/// chỗ macOS 26 đặt OSD của nó). 16 ô như OSD của macOS; bước mịn tô một phần ô.
@MainActor
final class BrightnessOSD {
    private var panel: NSPanel?
    private let content = OSDContent()
    private var hideTask: DispatchWorkItem?
    private(set) var shownOn: CGDirectDisplayID?

    static let size = NSSize(width: 300, height: 64)

    var isVisible: Bool { (panel?.isVisible ?? false) && (panel?.alphaValue ?? 0) > 0 }
    var frame: NSRect? { panel?.frame }
    var isDimmed: Bool { content.dimmed }
    var isBoosted: Bool { content.boosted }
    var text: String { "\(content.title) \(content.percent)%" }

    /// `value`: vị trí thanh 0…1 (tô các ô); `percent`: số hiện (trên 100 khi tăng sáng).
    func show(value: Double, percent: Int, title: String, dimmed: Bool, boosted: Bool, on id: CGDirectDisplayID) {
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }) else { return }
        content.value = value
        content.percent = percent
        content.title = title
        content.dimmed = dimmed
        content.boosted = boosted
        let panel = self.panel ?? makePanel()
        let area = screen.visibleFrame
        panel.setFrame(NSRect(x: area.maxX - Self.size.width - 12, y: area.maxY - Self.size.height - 10,
                              width: Self.size.width, height: Self.size.height), display: true)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.orderFrontRegardless()
        shownOn = id
        hideTask?.cancel()
        let task = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.fadeOut() } }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: task)
    }

    private func fadeOut() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel, panel.alphaValue == 0 else { return }
                panel.orderOut(nil)
                self.shownOn = nil
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))   // trên cả app toàn màn hình
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = NSHostingView(rootView: BrightnessOSDView(content: content))
        self.panel = panel
        return panel
    }
}

private struct BrightnessOSDView: View {
    let content: OSDContent

    var body: some View {
        let percent = content.percent
        HStack(spacing: 12) {
            Image(systemName: content.value >= 0.5 ? "sun.max.fill" : "sun.min.fill")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(content.dimmed ? .secondary : .primary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(content.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(content.dimmed ? "\(percent)% · tối thêm" : content.boosted ? "\(percent)% · tăng sáng" : "\(percent)%")
                        .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                }
                ChicletBar(value: content.value)
            }
        }
        .padding(.horizontal, 16)
        .frame(width: BrightnessOSD.size.width, height: BrightnessOSD.size.height)
        .popoverGlass(cornerRadius: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("OSD độ sáng")
        .accessibilityValue("\(content.title) \(percent)%")
    }
}

/// 16 ô; ô đang dở (bước mịn 1/64) tô một phần.
private struct ChicletBar: View {
    let value: Double

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<BrightnessStep.chiclets, id: \.self) { i in
                let fill = min(max(value * Double(BrightnessStep.chiclets) - Double(i), 0), 1)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.primary.opacity(0.16))
                        Rectangle().fill(.primary).frame(width: g.size.width * fill)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 1.5, style: .continuous))
                }
            }
        }
        .frame(height: 6)
    }
}
