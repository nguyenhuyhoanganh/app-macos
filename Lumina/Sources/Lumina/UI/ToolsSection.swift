import LuminaCore
import SwiftUI

/// Một công cụ trong mục "Công cụ". Thêm công cụ mới = thêm một `ToolItem` vào `ToolsSection.tools`
/// (và, nếu có trang riêng, một nhánh trong `pageContent(for:)` / `pageContentHeight(for:)`).
/// - `.toggle`: bật/tắt (vd Ngăn ngủ).
/// - `.disclosure`: bấm để mở trang riêng của nó (vd bản đồ Sắp xếp, bảng Xoay). Trang thay chỗ danh sách
///   ngay trong mục, có nút quay lại — không sổ dài thêm xuống dưới.
/// Công cụ đang có hiệu lực (`active`) và có `quickOff` thì hiện một icon phát sáng ở hàng tiêu đề
/// của mục — bên ngoài danh sách — bấm icon đó là tắt, không cần mở mục ra.
struct ToolItem: Identifiable {
    enum Kind {
        case toggle(Binding<Bool>)
        case disclosure
    }

    let id: String
    let title: String
    let symbol: String
    /// Biểu tượng khi đang có hiệu lực, nếu khác `symbol`.
    var activeSymbol: String?
    let status: String
    let help: String
    let kind: Kind
    var active = false
    var quickOff: (() -> Void)?
    var quickOffLabel = ""
    /// Ghi chú cảnh báo nhỏ (icon ⚠︎ cạnh công tắc, nội dung khi rê chuột).
    var note: String?

    var currentSymbol: String { active ? activeSymbol ?? symbol : symbol }
    var showsBadge: Bool { active && quickOff != nil }
}

/// Mục "Công cụ": một thẻ như thẻ màn hình. Bấm hàng tiêu đề để sổ ra danh sách công cụ
/// (accordion chung với danh sách chế độ của các màn: mở cái này thì cái kia đóng).
/// Phần sổ ra cao tối đa `maxContentHeight` (và không quá chỗ còn lại trên màn), dài hơn thì cuộn bên trong.
struct ToolsSection: View {
    @Environment(AppState.self) private var app
    @Environment(PanelLayout.self) private var layout

    static let rowHeight: CGFloat = 44
    static let rowSpacing: CGFloat = 4
    static let listTopPadding: CGFloat = 10
    static let detailPadding: CGFloat = 8
    static let mapHeight: CGFloat = 150
    static let rotateRowHeight: CGFloat = 30
    static let rotateRowSpacing: CGFloat = 4
    static let mainRowHeight: CGFloat = 28
    static let mainRowSpacing: CGFloat = 8
    /// Đủ cho danh sách 6 công cụ hoặc trang Sắp xếp; nhiều hơn thì cuộn, popover không dài thêm.
    static let maxContentHeight: CGFloat = 294

    private var rotatable: [DisplaySnapshot] { app.displays.filter(\.canRotate) }

    private var tools: [ToolItem] {
        var list = [
            ToolItem(id: "sleep", title: "Ngăn ngủ", symbol: "cup.and.heat.waves",
                     activeSymbol: "cup.and.heat.waves.fill",
                     status: app.preventSleep ? "Đang giữ màn hình thức" : "Tắt",
                     help: "Giữ màn hình và máy không tự ngủ khi để yên",
                     kind: .toggle(Binding(get: { app.preventSleep },
                                           set: { on in withAnimation(.smooth(duration: 0.25)) { app.preventSleep = on } })),
                     active: app.preventSleep,
                     quickOff: { withAnimation(.smooth(duration: 0.25)) { app.preventSleep = false } },
                     quickOffLabel: "Tắt Ngăn ngủ"),
            ToolItem(id: "arrange", title: "Sắp xếp màn hình",
                     symbol: "arrow.up.and.down.and.arrow.left.and.right",
                     status: "\(app.displays.count) màn hình · màn chính: "
                         + (app.displays.first(where: \.isMain).map(Self.shortName) ?? "—"),
                     help: "Kéo-thả để đổi vị trí các màn hình, chọn màn chính",
                     kind: .disclosure),
        ]
        if app.canSyncBrightness, let source = app.syncSource {
            var nits = app.nits(for: source).map { "≈ \(Int($0.rounded())) nit" } ?? ""
            // Màn phụ không theo kịp (sáng/tối hơn mức nó làm được): ghi rõ, màn chuẩn vẫn kéo tiếp được.
            if app.brightnessSync, let capped = app.displays.first(where: { app.syncLimit(for: $0) != .none }) {
                let p = app.profile(for: capped)
                nits += app.syncLimit(for: capped) == .atMax
                    ? " · \(Self.shortName(capped)) kịch \(Int(p.maxNits))"
                    : " · \(Self.shortName(capped)) tối nhất \(Int(p.minNits))"
            }
            list.insert(ToolItem(
                id: "sync", title: "Đồng bộ độ sáng", symbol: "sun.max", activeSymbol: "sun.max.fill",
                status: app.brightnessSync ? "Theo \(Self.shortName(source)) · \(nits)" : "Tắt · mỗi màn chỉnh riêng",
                help: "Các màn khác sáng bằng \(Self.shortName(source)) (theo nit ước lượng). Kéo thanh của màn khác để bù cho khớp mắt.",
                kind: .toggle(Binding(get: { app.brightnessSync },
                                      set: { on in withAnimation(.smooth(duration: 0.25)) { app.brightnessSync = on } })),
                active: app.brightnessSync,
                quickOff: { withAnimation(.smooth(duration: 0.25)) { app.brightnessSync = false } },
                quickOffLabel: "Tắt đồng bộ độ sáng",
                note: app.brightnessSync && app.syncSourceAutoBrightness
                    ? "\(Self.shortName(source)) đang bật “Tự động điều chỉnh độ sáng”: khi phòng sáng, macOS có thể đẩy màn sáng thêm (tới ~1000 nit) mà thanh độ sáng không đổi, nên các màn khác có thể tối hơn. Tắt nó trong Cài đặt hệ thống › Màn hình để đồng bộ chính xác."
                    : nil), at: 1)
        }
        if app.canMirror {
            let main = app.displays.first(where: \.isMain).map(Self.shortName) ?? "màn chính"
            list.append(ToolItem(
                id: "mirror", title: "Phản chiếu màn hình", symbol: "rectangle.on.rectangle",
                activeSymbol: "rectangle.fill.on.rectangle.fill",
                status: app.isMirroring ? "Mọi màn đang hiện giống \(main)" : "Tắt · mỗi màn một desktop (mở rộng)",
                help: "Bật: mọi màn hiện giống màn chính (phản chiếu). Tắt: mở rộng, mỗi màn một desktop",
                kind: .toggle(Binding(get: { app.isMirroring }, set: { app.setMirroring($0) })),
                active: app.isMirroring,
                quickOff: { app.setMirroring(false) },
                quickOffLabel: "Tắt phản chiếu"))
        }
        if app.canToggleBuiltIn {
            let off = app.builtInDisabled != nil
            let others = app.displays.filter { !$0.isBuiltIn }.map(Self.shortName).joined(separator: ", ")
            list.append(ToolItem(
                id: "builtin-off", title: "Tắt màn tích hợp", symbol: "laptopcomputer", activeSymbol: "laptopcomputer.slash",
                status: off ? "Đang tắt · chỉ dùng \(others)" : "Bật · tắt để chỉ dùng màn ngoài",
                help: "Tắt hẳn màn MacBook như khi gập máy, chỉ dùng màn ngoài. Rút màn ngoài hoặc thoát Lumina thì màn tích hợp tự bật lại.",
                kind: .toggle(Binding(get: { app.builtInDisabled != nil }, set: { app.setBuiltInEnabled(!$0) })),
                active: off,
                quickOff: { app.setBuiltInEnabled(true) },
                quickOffLabel: "Bật lại màn tích hợp"))
        }
        let rotatable = rotatable
        if MonitorPanel.canRotateAtAll, !rotatable.isEmpty {
            let rotated = rotatable.filter { $0.rotation != 0 }
            list.append(ToolItem(
                id: "rotate", title: "Xoay màn hình", symbol: "rotate.right", activeSymbol: "rotate.right.fill",
                status: rotated.isEmpty ? "Không xoay"
                                        : rotated.map { "\(Self.shortName($0)) \($0.rotation)°" }.joined(separator: ", "),
                help: "Xoay màn hình 90°, 180°, 270°",
                kind: .disclosure,
                active: !rotated.isEmpty,
                quickOff: { app.resetRotation() },
                quickOffLabel: "Bỏ xoay màn hình"))
        }
        return list
    }

    static func shortName(_ d: DisplaySnapshot) -> String { d.isBuiltIn ? "Tích hợp" : d.name }

    var body: some View {
        let all = tools
        let open = layout.toolsOpen
        // Trang riêng của một công cụ (Sắp xếp, Xoay…) thay chỗ danh sách, có nút quay lại.
        let page = layout.openTool.flatMap { id in all.first { $0.id == id && Self.hasPage(id) } }
        let natural = page.map { pageHeight(for: $0.id) } ?? listHeight(all)
        // Không quá `maxContentHeight`, và màn thấp (vd màn tích hợp) thì không quá chỗ còn lại.
        let height = DevTools.isSnapshot ? natural
            : min(natural, Self.maxContentHeight, max(layout.toolsBudget, Self.rowHeight * 3))
        let scrolls = natural > height + 0.5
        VStack(spacing: 0) {
            // + lề platter (2 × 10) và lề trên (8)
            header(all).measure { layout.toolsChromeHeight = $0 + 28 }
            // Nội dung luôn nằm trong cây view; chỉ chiều cao được animate (giống danh sách chế độ).
            // Vào trang: danh sách trượt sang trái, trang vào từ phải; quay lại thì ngược lại.
            ZStack(alignment: .top) {
                if let page {
                    scrollable(scrolls) { pageView(page) }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    scrollable(scrolls) { list(all) }
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
                .frame(height: open ? height : 0, alignment: .top)
                .clipped()
                .opacity(open ? 1 : 0)
                .allowsHitTesting(open)
                .accessibilityHidden(!open)
        }
        .platter(padding: 10)
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }

    @ViewBuilder private func scrollable<Content: View>(_ scrolls: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        if scrolls {
            ScrollView { content() }.scrollIndicators(.automatic)
        } else {
            content()
        }
    }

    static func hasPage(_ id: String) -> Bool { id == "arrange" || id == "rotate" }

    private func listHeight(_ all: [ToolItem]) -> CGFloat {
        let n = all.count
        return Self.listTopPadding + CGFloat(n) * Self.rowHeight + CGFloat(max(n - 1, 0)) * Self.rowSpacing
    }

    /// Trang = hàng đầu trang (quay lại) + khung nội dung.
    private func pageHeight(for id: String) -> CGFloat {
        Self.listTopPadding + Self.rowHeight + Self.rowSpacing + 2 * Self.detailPadding + pageContentHeight(for: id)
    }

    private func pageContentHeight(for id: String) -> CGFloat {
        switch id {
        case "arrange":
            return Self.mapHeight + (app.displays.count > 1 ? Self.mainRowSpacing + Self.mainRowHeight : 0)
        case "rotate":
            let n = CGFloat(rotatable.count)
            return n * Self.rotateRowHeight + max(n - 1, 0) * Self.rotateRowSpacing
        default:
            return 0
        }
    }

    // MARK: Tiêu đề

    private func header(_ all: [ToolItem]) -> some View {
        let active = all.filter(\.showsBadge)
        let toggleOpen = { withAnimation(PopoverView.expand) { layout.toolsOpen.toggle() } }
        return HStack(spacing: 8) {
            Button(action: toggleOpen) {
                HStack(spacing: 10) {
                    Image(systemName: "wrench.and.screwdriver")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.hierarchical)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Theme.chip))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Công cụ").font(.system(size: 13, weight: .semibold))
                        Text(active.isEmpty ? "\(all.count) công cụ"
                                            : active.map(\.title).joined(separator: ", ") + " đang bật")
                            .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Công cụ")
            .accessibilityValue(layout.toolsOpen ? "đang mở" : "đang đóng")

            // Icon phát sáng của công cụ đang bật: nằm ngoài danh sách, bấm là tắt.
            ForEach(active) { QuickOffBadge(item: $0) }

            Button(action: toggleOpen) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(layout.toolsOpen ? 180 : 0))
                    .frame(width: 22, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .animation(.smooth(duration: 0.25), value: active.map(\.id))
    }

    // MARK: Danh sách và trang

    private func list(_ all: [ToolItem]) -> some View {
        VStack(spacing: Self.rowSpacing) {
            ForEach(all) { item in
                ToolRow(item: item) {
                    switch item.kind {
                    case .toggle(let value): value.wrappedValue.toggle()
                    case .disclosure: withAnimation(PopoverView.expand) { layout.openTool = item.id }
                    }
                }
            }
        }
        .padding(.top, Self.listTopPadding)
    }

    private func pageView(_ item: ToolItem) -> some View {
        VStack(spacing: Self.rowSpacing) {
            ToolPageHeader(item: item) { withAnimation(PopoverView.expand) { layout.openTool = nil } }
            pageContent(for: item.id)
                .padding(Self.detailPadding)
                .frame(maxWidth: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.platter)
                }
        }
        .padding(.top, Self.listTopPadding)
    }

    @ViewBuilder private func pageContent(for id: String) -> some View {
        switch id {
        case "arrange": ArrangePanel()
        case "rotate": RotatePanel(displays: rotatable)
        default: EmptyView()
        }
    }
}

/// Đầu trang riêng của một công cụ: cả hàng là nút quay lại danh sách (mũi tên trái), kèm biểu tượng,
/// tên và trạng thái của công cụ.
private struct ToolPageHeader: View {
    let item: ToolItem
    let back: () -> Void

    var body: some View {
        Button(action: back) {
            HStack(spacing: 10) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.chip))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(item.status).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: item.currentSymbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.accentBlue))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .frame(height: ToolsSection.rowHeight)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.platter)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Quay lại danh sách công cụ")
        .accessibilityLabel("Quay lại danh sách công cụ")
        .accessibilityValue(item.title)
    }
}

/// Một hàng công cụ: vòng tròn biểu tượng + tên + trạng thái; bên phải là công tắc (bật/tắt)
/// hoặc mũi tên (mở trang riêng). Bấm cả hàng là bật/tắt hoặc mở trang.
private struct ToolRow: View {
    let item: ToolItem
    let action: () -> Void

    var body: some View {
        let on = item.active
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: item.currentSymbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(on ? AnyShapeStyle(Theme.accentBlue) : AnyShapeStyle(Theme.chip)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(item.status).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                trailing
            }
            .padding(.horizontal, 8)
            .frame(height: ToolsSection.rowHeight)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.platter)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.help)
        .accessibilityLabel(item.title)
        .accessibilityValue(item.status)
        .accessibilityAddTraits(isToggle ? .isToggle : [])
        .animation(.smooth(duration: 0.2), value: on)
    }

    private var isToggle: Bool {
        if case .toggle = item.kind { return true }
        return false
    }

    @ViewBuilder private var trailing: some View {
        if let note = item.note {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .help(note)
                .accessibilityLabel("Lưu ý: \(note)")
        }
        switch item.kind {
        case .toggle(let value):
            MiniSwitch(isOn: value.wrappedValue)
        case .disclosure:
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22)
        }
    }
}

/// Công tắc mini chỉ để hiển thị (cả hàng là nút bấm), cùng kiểu công tắc "Mở cùng máy".
private struct MiniSwitch: View {
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? AnyShapeStyle(Theme.accentBlue) : AnyShapeStyle(Color.primary.opacity(0.16)))
            .frame(width: 26, height: 15)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .padding(1.5)
            }
            .accessibilityHidden(true)
    }
}

/// Icon phát sáng của một công cụ đang bật, đặt ở tiêu đề mục Công cụ. Bấm là tắt công cụ;
/// rê chuột vào thì hiện dấu × để báo trước.
private struct QuickOffBadge: View {
    let item: ToolItem
    @ViewState private var hovering = false

    var body: some View {
        Button {
            item.quickOff?()
        } label: {
            ZStack {
                Circle().fill(Theme.accentBlue)
                Image(systemName: hovering ? "xmark" : item.currentSymbol)
                    .font(.system(size: hovering ? 10 : 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 26, height: 26)
            // Quầng sáng hai lớp: lõi đậm sát viền + toả rộng mờ.
            .shadow(color: Theme.accentBlue.opacity(0.85), radius: 4)
            .shadow(color: Theme.accentBlue.opacity(0.45), radius: 11)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(item.title) đang bật — bấm để tắt")
        .accessibilityLabel(item.quickOffLabel)
        .transition(.scale(scale: 0.5).combined(with: .opacity))
    }
}

/// Bảng Sắp xếp: bản đồ kéo-thả + chọn màn chính (màn có menu bar và Dock).
private struct ArrangePanel: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let displays = app.displays
        VStack(spacing: ToolsSection.mainRowSpacing) {
            DisplayMapView()
            if displays.count > 1 {
                HStack(spacing: 8) {
                    Text("Màn chính").font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    SegmentedChips(options: displays.map(ToolsSection.shortName),
                                   selected: displays.firstIndex(where: \.isMain),
                                   accessibilityLabel: { "Màn chính \(ToolsSection.shortName(displays[$0]))" }) {
                        app.makeMain(displays[$0])
                    }
                }
                .frame(height: ToolsSection.mainRowHeight)
            }
        }
    }
}

/// Bảng Xoay: mỗi màn một hàng, chọn 0° / 90° / 180° / 270°. Xoay xong chờ xác nhận như đổi độ phân giải.
private struct RotatePanel: View {
    @Environment(AppState.self) private var app
    let displays: [DisplaySnapshot]

    static let angles = [0, 90, 180, 270]

    var body: some View {
        VStack(spacing: ToolsSection.rotateRowSpacing) {
            ForEach(displays) { d in
                HStack(spacing: 8) {
                    Image(systemName: d.isBuiltIn ? "laptopcomputer" : "display")
                        .font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 18)
                    Text(ToolsSection.shortName(d)).font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 4)
                    SegmentedChips(options: Self.angles.map { "\($0)°" },
                                   selected: Self.angles.firstIndex(of: d.rotation),
                                   itemWidth: 40,
                                   accessibilityLabel: { "Xoay \(ToolsSection.shortName(d)) \(Self.angles[$0]) độ" }) {
                        app.rotate(d, to: Self.angles[$0])
                    }
                }
                .frame(height: ToolsSection.rotateRowHeight)
            }
        }
    }
}

/// Bản đồ thu nhỏ bố cục màn hình. Kéo một màn rồi thả: tự hít vào cạnh màn bên cạnh và áp dụng.
struct DisplayMapView: View {
    @Environment(AppState.self) private var app

    @ViewState private var dragging: CGDirectDisplayID?
    @ViewState private var translation: CGSize = .zero

    private static let inset: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let displays = app.displays
            let map = MapTransform(displays.map(\.bounds), in: geo.size, inset: Self.inset)
            ZStack(alignment: .topLeading) {
                Color.clear   // khung nền do platter bên ngoài vẽ — không lồng thêm một lớp

                // Vị trí sẽ hít vào khi thả (khung nét đứt)
                if let id = dragging, let d = displays.first(where: { $0.id == id }) {
                    let snapped = snappedRect(for: d, displays: displays, scale: map.scale)
                    let r = map.rect(snapped)
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Theme.accentBlue, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }

                ForEach(displays) { d in
                    let r = map.rect(d.bounds)
                    let isDragging = dragging == d.id
                    DisplayTile(display: d, highlighted: isDragging)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX + (isDragging ? translation.width : 0),
                                y: r.minY + (isDragging ? translation.height : 0))
                        .zIndex(isDragging ? 1 : 0)
                        .gesture(DragGesture(minimumDistance: 2)
                            .onChanged { g in
                                dragging = d.id
                                translation = g.translation
                            }
                            .onEnded { g in
                                let proposed = CGPoint(x: d.bounds.minX + g.translation.width / map.scale,
                                                       y: d.bounds.minY + g.translation.height / map.scale)
                                app.moveDisplay(d.id, to: proposed)
                                withAnimation(.smooth(duration: 0.25)) {
                                    dragging = nil
                                    translation = .zero
                                }
                            })
                        .accessibilityElement()
                        .accessibilityLabel("\(d.name), \(Int(d.bounds.width))×\(Int(d.bounds.height))\(d.isMain ? ", màn chính" : "")")
                        .accessibilityHint("Kéo để đổi vị trí màn hình")
                }
            }
            .animation(.smooth(duration: 0.3), value: displays.map(\.bounds))
        }
        .frame(height: ToolsSection.mapHeight)
    }

    private func snappedRect(for d: DisplaySnapshot, displays: [DisplaySnapshot], scale: CGFloat) -> CGRect {
        let proposed = CGRect(x: d.bounds.minX + translation.width / scale,
                              y: d.bounds.minY + translation.height / scale,
                              width: d.bounds.width, height: d.bounds.height)
        let origin = ArrangementPlanner.snap(proposed, others: displays.filter { $0.id != d.id }.map(\.bounds))
        return CGRect(origin: origin, size: d.bounds.size)
    }
}

/// Đổi toạ độ toàn cục (pt) sang toạ độ bản đồ: thu nhỏ cả bố cục cho vừa khung, căn giữa.
struct MapTransform {
    let scale: CGFloat
    let origin: CGPoint
    let offset: CGPoint

    init(_ rects: [CGRect], in size: CGSize, inset: CGFloat) {
        let union = rects.reduce(CGRect.null) { $0.union($1) }
        let u = union.isNull ? CGRect(x: 0, y: 0, width: 1, height: 1) : union
        // Chừa chỗ để kéo một màn ra mép mà vẫn nằm trong khung.
        let s = min((size.width - 2 * inset) / u.width, (size.height - 2 * inset) / u.height)
        scale = s
        origin = u.origin
        offset = CGPoint(x: (size.width - u.width * s) / 2, y: (size.height - u.height * s) / 2)
    }

    func rect(_ r: CGRect) -> CGRect {
        CGRect(x: offset.x + (r.minX - origin.x) * scale, y: offset.y + (r.minY - origin.y) * scale,
               width: r.width * scale, height: r.height * scale)
    }
}

/// Một màn trên bản đồ. Màn chính có vạch menu bar phía trên.
/// Một màn trên bản đồ, vẽ theo hình thật như Cài đặt hệ thống: màn có tai thỏ thì khoét rãnh ở giữa
/// mép trên, màn OLED có Dynamic Island thì có viên thuốc đen dưới mép trên, màn khác là chữ nhật trơn.
/// Màn chính có vạch menu bar (tách hai bên nếu có tai thỏ/đảo).
private struct DisplayTile: View {
    let display: DisplaySnapshot
    let highlighted: Bool

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let cut = CutoutMetrics(display.topCutout, in: size)
            let shape = DisplayTileShape(cutout: display.topCutout)
            ZStack(alignment: .top) {
                shape.fill(highlighted ? Theme.accentBlue.opacity(0.62) : Color.primary.opacity(0.16))
                shape.stroke(highlighted ? Theme.accentBlue : Color.primary.opacity(0.24), lineWidth: 1)
                if display.isMain { menuBar(shape: shape, size: size) }
                if case .island = display.topCutout {
                    Capsule().fill(Color.black.opacity(0.85))
                        .frame(width: cut.width, height: cut.height)
                        .padding(.top, cut.height * 0.55)
                }
                Text(display.isBuiltIn ? "Tích hợp" : display.name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(highlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(shape)
        }
    }

    /// Menu bar của màn chính: dải sáng sát mép trên, trải hết bề ngang, cắt theo hình ô màn
    /// (nên tai thỏ tự khoét dải làm hai, góc trên bo theo ô) — như Cài đặt hệ thống › Màn hình.
    private func menuBar(shape: DisplayTileShape, size: CGSize) -> some View {
        Rectangle()
            .fill(Color.white.opacity(highlighted ? 0.9 : 0.78))
            .frame(height: min(max(size.height * 0.07, 3.5), 7))
            .frame(maxHeight: .infinity, alignment: .top)
            .clipShape(shape)
    }
}

/// Kích thước tai thỏ/đảo trên ô bản đồ: phóng to hơn tỉ lệ thật một chút cho dễ thấy ở ô nhỏ.
private struct CutoutMetrics {
    let width: CGFloat
    let height: CGFloat

    init(_ cutout: TopCutout, in size: CGSize) {
        let fraction: Double
        switch cutout {
        case .none: fraction = 0
        case .notch(let f), .island(let f): fraction = f
        }
        width = min(max(size.width * fraction * 1.35, 14), size.width * 0.45)
        height = min(max(size.height * 0.075, 4), 9)
    }
}

/// Ô màn: chữ nhật bo góc, có tai thỏ thì khoét rãnh (góc dưới bo tròn) ở giữa mép trên.
private struct DisplayTileShape: Shape {
    let cutout: TopCutout

    func path(in rect: CGRect) -> Path {
        let body = Path(roundedRect: rect, cornerRadius: 6, style: .continuous)
        guard case .notch = cutout else { return body }
        let m = CutoutMetrics(cutout, in: rect.size)
        let notch = Path(roundedRect: CGRect(x: rect.midX - m.width / 2, y: rect.minY - m.height,
                                             width: m.width, height: m.height * 2),
                         cornerRadius: min(m.height * 0.75, 4), style: .continuous)
        return body.subtracting(notch)
    }
}
