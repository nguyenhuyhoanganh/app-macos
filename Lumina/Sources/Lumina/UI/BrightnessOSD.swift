import AppKit
import LuminaCore
import SwiftUI

@MainActor @Observable
final class OSDContent {
    var value = 0.0
    var percent = 0
    var title = ""
    var symbol = "sun.max.fill"
    var dimmed = false
    var boosted = false
    /// Đang bung ra (hiện nội dung) hay thu về sát tai thỏ / thành viên thuốc nhỏ.
    var expanded = false
    var style: OSDStyle = .notch
    /// Bề rộng phần khoét (tai thỏ / đảo camera; 0 = không có), chiều cao khối đen và khoảng cách tới mép trên.
    var cutoutWidth: CGFloat = 0
    var height: CGFloat = 32
    var topInset: CGFloat = 0
}

/// Kiểu dải theo màn đặt nó: nối liền tai thỏ; viên thuốc ôm đảo camera (MacBook Pro OLED có Dynamic Island);
/// hoặc viên thuốc nổi kiểu Dynamic Island ở giữa mép trên (màn không có phần khoét).
enum OSDStyle: Equatable {
    case notch, island, floating
}

/// Bảng độ sáng kiểu tai thỏ khi bấm phím độ sáng: một dải đen nối liền tai thỏ, luôn ở màn có tai thỏ
/// (màn chính MacBook) kể cả khi chỉnh màn phụ — như BetterDisplay + Alcove. Chỉ có icon (mặt trời: màn tích hợp,
/// màn hình: màn ngoài), chữ "Display" và thanh độ sáng. MacBook Pro OLED (đảo camera thay tai thỏ): viên thuốc ôm
/// quanh đảo như Dynamic Island. Không có màn nào có phần khoét (vd màn MacBook đang tắt): viên thuốc nổi kiểu
/// Dynamic Island ở giữa mép trên màn chính. Bung ra khi hiện, thu về khi ẩn.
@MainActor
final class BrightnessOSD {
    private var panel: NSPanel?
    private let content = OSDContent()
    private var hideTask: DispatchWorkItem?
    private(set) var shownOn: CGDirectDisplayID?

    /// Bề rộng mỗi bên tai thỏ.
    static let wing: CGFloat = 150

    var isVisible: Bool { panel?.isVisible ?? false }
    var frame: NSRect? { panel?.frame }
    var isDimmed: Bool { content.dimmed }
    var isBoosted: Bool { content.boosted }
    var symbol: String { content.symbol }
    var style: OSDStyle { content.style }
    var text: String { "\(content.title) \(content.percent)%" }

    /// Màn đặt dải: màn có phần khoét (tai thỏ / đảo), không có thì màn chính (màn có menu bar).
    static func hostScreen() -> NSScreen? {
        NSScreen.screens.first { notchWidth($0) > 0 } ?? NSScreen.screens.first
    }

    /// Kiểu và kích thước khối đen trên màn này. LUMINA_FAKE_CUTOUT=island|none chỉ để xem trước khi phát triển.
    static func layout(for screen: NSScreen) -> (style: OSDStyle, cutout: CGFloat, height: CGFloat, inset: CGFloat) {
        let fake = ProcessInfo.processInfo.environment["LUMINA_FAKE_CUTOUT"]
        let cutout = fake == "none" ? 0 : notchWidth(screen)
        guard cutout > 0 else { return (.floating, 0, 30, 6) }
        let safeTop = screen.safeAreaInsets.top
        let kind = TopCutout.detect(safeAreaTop: Double(safeTop), leftArea: screen.auxiliaryTopLeftArea.map { Double($0.width) },
                                    rightArea: screen.auxiliaryTopRightArea.map { Double($0.width) },
                                    screenWidth: Double(screen.frame.width), name: screen.localizedName)
        if fake == "island" || { if case .island = kind { return true } else { return false } }() {
            return (.island, cutout, max(safeTop - 4, 24), 3)   // ôm đảo camera, cách mép trên một chút
        }
        return (.notch, cutout, max(safeTop, 24), 0)
    }

    /// `value`: vị trí thanh 0…1; `percent`: chỉ cho trợ năng/kiểm thử (không hiện); `symbol`: icon của màn vừa chỉnh.
    func show(value: Double, percent: Int, symbol: String, dimmed: Bool, boosted: Bool) {
        guard let screen = Self.hostScreen(), let id = screen.displayID else { return }
        let l = Self.layout(for: screen)
        let width = l.cutout + 2 * Self.wing
        // Có phần khoét: canh giữa nó (vùng menu bar trái/phải có thể không bằng nhau).
        let centerX = l.cutout > 0
            ? screen.frame.minX + (screen.auxiliaryTopLeftArea?.width ?? (screen.frame.width - l.cutout) / 2) + l.cutout / 2
            : screen.frame.midX
        let frame = NSRect(x: (centerX - width / 2).rounded(), y: screen.frame.maxY - l.height - l.inset,
                           width: width, height: l.height + l.inset)

        content.value = value
        content.percent = percent
        content.title = "Display"
        content.symbol = symbol
        content.dimmed = dimmed
        content.boosted = boosted

        let panel = self.panel ?? makePanel()
        let fresh = !panel.isVisible || shownOn != id || panel.frame != frame || !content.expanded
        if fresh {
            content.expanded = false
            content.style = l.style
            content.cutoutWidth = l.cutout
            content.height = l.height
            content.topInset = l.inset
            panel.setFrame(frame, display: false)
            panel.orderFrontRegardless()
            DispatchQueue.main.async { [content] in
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { content.expanded = true }
            }
        }
        shownOn = id
        hideTask?.cancel()
        let task = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.collapse() } }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: task)
    }

    private func collapse() {
        withAnimation(.easeIn(duration: 0.22)) { content.expanded = false }
        let task = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.content.expanded else { return }
                self.panel?.orderOut(nil)
                self.shownOn = nil
            }
        }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26, execute: task)
    }

    /// Ảnh của dải đang hiện (vẽ lại từ view, không cần quyền ghi màn hình) — cho bài kiểm thử.
    func snapshotPNG() -> Data? {
        guard let view = panel?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    /// Bề rộng tai thỏ (điểm): phần giữa hai vùng menu bar hai bên; 0 nếu màn không có tai thỏ.
    static func notchWidth(_ screen: NSScreen) -> CGFloat {
        guard screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea?.width,
              let r = screen.auxiliaryTopRightArea?.width else { return 0 }
        return max(screen.frame.width - l - r, 0)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 2 * Self.wing, height: 32),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        // Trên menu bar và trên lớp tai thỏ của app khác (Alcove…), kể cả khi có app toàn màn hình.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.contentView = NSHostingView(rootView: NotchOSDView(content: content))
        self.panel = panel
        return panel
    }
}

private struct NotchOSDView: View {
    let content: OSDContent

    var body: some View {
        let wing = BrightnessOSD.wing
        let full = content.cutoutWidth + 2 * wing
        let radius = min(content.height * 0.42, 14)
        let shape = content.style == .notch
            ? AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous))
            : AnyShape(Capsule(style: .continuous))
        // Thu về: sát tai thỏ / bằng đảo camera / viên thuốc nhỏ (kiểu nổi).
        let collapsed = content.style == .floating ? content.height * 3 : max(content.cutoutWidth, 2 * radius)
        ZStack(alignment: .top) {
            shape.fill(.black)
                .frame(width: content.expanded ? full : collapsed, height: content.height)
                .opacity(content.style == .floating && !content.expanded ? 0 : 1)
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: content.symbol).font(.system(size: 14, weight: .semibold)).frame(width: 20)
                    Text(content.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                }
                .padding(.leading, 16)
                .frame(width: wing, alignment: .leading)
                Color.clear.frame(width: content.cutoutWidth)
                LevelBar(value: content.value, dimmed: content.dimmed, boosted: content.boosted)
                    .padding(.trailing, 18)
                    .frame(width: wing, alignment: .trailing)
            }
            .frame(width: full, height: content.height)
            .foregroundStyle(.white)
            .opacity(content.expanded ? 1 : 0)
        }
        .padding(.top, content.topInset)
        .frame(width: full, height: content.height + content.topInset, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("OSD độ sáng")
        .accessibilityValue("\(content.title) \(content.percent)%")
    }
}

/// Thanh độ sáng liền: xanh bạc hà bình thường, xám khi đang làm tối thêm, cam khi tăng sáng vượt 100%.
private struct LevelBar: View {
    let value: Double
    let dimmed: Bool
    let boosted: Bool

    var body: some View {
        let tint: Color = boosted ? Color(red: 1.0, green: 0.72, blue: 0.30)
            : dimmed ? .white.opacity(0.55) : Color(red: 0.40, green: 0.85, blue: 0.74)
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(tint).frame(width: max(g.size.height, g.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(width: 104, height: 6)
        .animation(.easeOut(duration: 0.12), value: value)
    }
}
