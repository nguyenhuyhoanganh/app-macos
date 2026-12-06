import AppKit
import SwiftUI

/// Vùng thả ở notch: chỉ xuất hiện trong lúc đang kéo file. Rê file tới notch thì notch
/// "nở" ra và sáng lên; thả vào đó để mở kệ mới ngay dưới notch.
/// Màn không có notch: tuỳ chọn hiện một "notch ảo" ở giữa mép trên.
@MainActor
final class NotchZone {
    static let shared = NotchZone()
    private var panels: [NSPanel] = []
    private var hideTask: Task<Void, Never>?

    func setDragging(_ dragging: Bool) {
        if dragging {
            hideTask?.cancel()
            show()
        } else {
            // Đợi một chút: cú thả vào notch được xử lý sau sự kiện nhả chuột.
            hideTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                self?.hide()
            }
        }
    }

    private func show() {
        guard Prefs.isNotchDropEnabled, panels.isEmpty else { return }
        for screen in NSScreen.screens {
            guard let notch = Self.notchRect(on: screen) ?? (Prefs.notchEverywhere ? Self.virtualNotch(on: screen) : nil)
            else { continue }
            panels.append(makePanel(notch: notch, screen: screen))
        }
    }

    private func hide() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }

    /// Khung notch thật (toạ độ màn hình), suy ra từ hai vùng trống hai bên notch.
    static func notchRect(on screen: NSScreen) -> NSRect? {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        let height = screen.safeAreaInsets.top
        guard height > 0 else { return nil }
        let width = screen.frame.width - left.width - right.width
        guard width > 40 else { return nil }
        return NSRect(x: screen.frame.minX + left.width, y: screen.frame.maxY - height, width: width, height: height)
    }

    static func virtualNotch(on screen: NSScreen) -> NSRect {
        let menuBar = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        return NSRect(x: screen.frame.midX - 90, y: screen.frame.maxY - menuBar, width: 180, height: menuBar)
    }

    private func makePanel(notch: NSRect, screen: NSScreen) -> NSPanel {
        let grow = CGSize(width: 150, height: 64)
        let frame = NSRect(x: notch.midX - (notch.width + grow.width) / 2, y: notch.maxY - notch.height - grow.height,
                           width: notch.width + grow.width, height: notch.height + grow.height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let dropPoint = NSPoint(x: notch.midX, y: notch.minY - 12)
        let view = NotchDropView(notchSize: notch.size, isVirtual: Self.notchRect(on: screen) == nil) { providers in
            Task { @MainActor in
                let urls = await Drops.urls(from: providers)
                guard !urls.isEmpty else { return }
                let shelf = ShelfManager.shared.newShelf(urls: urls, near: dropPoint, placement: .nearCursor)
                ShelfManager.shared.markActive(shelf)
            }
        }
        panel.contentView = NSHostingView(rootView: view)
        panel.orderFrontRegardless()
        return panel
    }
}

private struct NotchDropView: View {
    let notchSize: CGSize
    let isVirtual: Bool
    let onDrop: ([NSItemProvider]) -> Void
    @ViewState private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                UnevenRoundedRectangle(bottomLeadingRadius: targeted ? 22 : 10, bottomTrailingRadius: targeted ? 22 : 10)
                    .fill(Color.black)
                    .overlay {
                        UnevenRoundedRectangle(bottomLeadingRadius: targeted ? 22 : 10, bottomTrailingRadius: targeted ? 22 : 10)
                            .strokeBorder(Color.accentColor.opacity(targeted ? 0.9 : (isVirtual ? 0.6 : 0.35)),
                                          lineWidth: targeted ? 2 : 1.5)
                    }
                    .shadow(color: Color.accentColor.opacity(targeted ? 0.8 : 0.4), radius: targeted ? 18 : 8)
                if targeted {
                    HStack(spacing: 8) {
                        Image(systemName: "tray.and.arrow.down.fill")
                        Text(L("Drop to open a shelf"))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.bottom, 14)
                    .transition(.opacity)
                }
            }
            .frame(width: notchSize.width + (targeted ? 140 : 10), height: notchSize.height + (targeted ? 54 : 4))
            .contentShape(Rectangle())
            .onDrop(of: Drops.acceptedTypes, isTargeted: $targeted) { providers in
                onDrop(providers)
                return true
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(duration: 0.3, bounce: 0.25), value: targeted)
    }
}
