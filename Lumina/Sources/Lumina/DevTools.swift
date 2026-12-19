import AppKit
import IOKit
import LuminaCore
import SwiftUI

/// Công cụ kiểm thử giao diện không cần quyền Screen Recording hay bấm chuột.
@MainActor
enum DevTools {
    static var expandLists: Bool { CommandLine.arguments.contains("--expand") }

    /// Render popover (dữ liệu thật) ra PNG @2x.
    static func snapshot(to path: String, after seconds: Double, then done: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            let view = PopoverView().environment(Shared.app).environment(PanelLayout()).frame(width: Theme.popoverWidth)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.nsImage,
               let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: path))
                print("snapshot \(path)")
            } else {
                print("snapshot FAILED")
            }
            done()
        }
    }

    static func selfTestRevert(displayArg: String, spec: String, snapshot path: String?) {
        let app = Shared.app
        let parts = spec.lowercased().split(separator: "x").compactMap { Int($0) }
        guard let id = UInt32(displayArg), let d = app.registry.display(id), parts.count == 2 else {
            print("selftest FAIL: bad args"); exit(2)
        }
        let original = d.current
        let target = Resolution(width: parts[0], height: parts[1], isHiDPI: original.isHiDPI)
        print("selftest: \(d.name) \(original.resolution.label) → \(target.label)")
        app.select(target, on: d)

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            app.registry.reload()
            let during = app.registry.display(id)?.current.resolution.label ?? "?"
            print("t+2s: mode=\(during) pending=\(app.pending?.summary ?? "nil") remaining=\(app.pending?.timer.remaining(at: Date()) ?? -1)s")
            if let path { snapshot(to: path, after: 0) {} }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 18) {
            app.registry.reload()
            let after = app.registry.display(id)?.current
            let ok = after?.id == original.id && app.pending == nil
            print("t+18s: mode=\(after?.resolution.label ?? "?") pending=\(app.pending == nil ? "nil" : "still") → \(ok ? "PASS tự hoàn tác" : "FAIL")")
            exit(ok ? 0 : 1)
        }
    }
}

extension DevTools {
    static var isSnapshot: Bool { CommandLine.arguments.contains("--snapshot") }
}

/// ScrollView bình thường; khi render ảnh (ImageRenderer không vẽ ScrollView) thì xếp phẳng.
struct OptionalScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        if DevTools.isSnapshot { content } else { ScrollView { content } }
    }
}

extension DevTools {
    /// Chẩn đoán: mở popover dưới icon trên màn ngoài, rồi mỗi 0,5 giây kiểm tra popover còn neo đúng
    /// (mép trên ngay dưới icon, nằm trọn trong vùng dùng được của màn) hay không.
    static func tracePopover(seconds: Double) {
        guard let controller = AppDelegate.statusItem else { print("no status item"); exit(2) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { controller.openOnExternalForTesting() }
        let start = Date()
        var bad = 0, samples = 0
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { t in
            MainActor.assumeIsolated {
                let el = Date().timeIntervalSince(start)
                guard el > 1.5 else { return }
                let p = controller.glassFrame
                var status = "no-anchor"
                if let a = controller.anchorFrame, let vis = controller.panelScreenFrame {
                    let topOK = abs(p.maxY - (a.minY - PopoverPlacement.gap)) < 1
                    let inside = vis.insetBy(dx: -1, dy: -1).contains(p)
                    let centered = abs(p.midX - a.midX) < 1 || p.minX <= vis.minX + 9 || p.maxX >= vis.maxX - 9
                    status = (topOK && inside && centered && controller.isShown) ? "OK" : "BAD(top=\(topOK) inside=\(inside) centered=\(centered) shown=\(controller.isShown))"
                    samples += 1
                    if status != "OK" { bad += 1 }
                    print(String(format: "%5.1f ", el) + "icon=\(NSStringFromRect(a)) panel=\(NSStringFromRect(p)) \(status)")
                } else {
                    print(String(format: "%5.1f ", el) + "icon=? (đang đổi cấu hình) panel=\(NSStringFromRect(p))")
                }
                fflush(stdout)
                if el > seconds {
                    t.invalidate()
                    print("RESULT samples=\(samples) bad=\(bad)")
                    exit(bad == 0 && samples > 0 ? 0 : 1)
                }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            print(String(format: "%5.1f ---- didChangeScreenParameters", Date().timeIntervalSince(start))); fflush(stdout)
        }
    }
}

extension DevTools {
    /// Mở panel thật dưới icon (màn ngoài) rồi chụp view hierarchy của nó ra PNG.
    /// Nền kính do WindowServer ghép nên không có trong ảnh; dùng để soát bố cục và control.
    static func panelSnapshot(to path: String) {
        guard let controller = AppDelegate.statusItem else { exit(2) }
        // Ảnh không có nền kính (nền trắng): ép giao diện sáng để chữ/nền phụ hiện rõ khi soát.
        if ProcessInfo.processInfo.environment["SNAPSHOT_LIGHT"] != nil { NSApp.appearance = NSAppearance(named: .aqua) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            controller.openOnExternalForTesting()
            let args = CommandLine.arguments
            if args.contains("--tools") || args.contains("--arrange") { controller.layout.toolsOpen = true }
            if args.contains("--arrange") { controller.layout.arrangeOpen = true }
            if args.contains("--rotate") { controller.layout.toolsOpen = true; controller.layout.openTool = "rotate" }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard let view = controller.panelContentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { print("FAILED"); exit(1) }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            print("panel \(NSStringFromRect(controller.panelFrame)) content=\(type(of: view)) appearance=\(view.effectiveAppearance.name.rawValue) → \(path)")
            exit(0)
        }
    }
}

extension DevTools {
    /// Đo animation giãn/thu của danh sách chế độ: ghi chiều cao tấm kính theo từng khung hình.
    /// Mượt = nhiều giá trị trung gian, đơn điệu, kéo dài ≈ thời lượng animation; giật = nhảy 1–2 bước.
    static func expandTest() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        let layout = c.layout
        var samples: [(t: CFTimeInterval, h: CGFloat)] = []
        let shadowRefresh = layout.onContentResize
        layout.onContentResize = { h in samples.append((CACurrentMediaTime(), h)); shadowRefresh?(h) }

        func step(_ name: String, after: Double, _ change: @escaping @MainActor () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + after) {
                samples.removeAll()
                let t0 = CACurrentMediaTime()
                // Lấy mẫu lớp render: chiều cao layer rộng bằng tấm kính, 120 lần/giây.
                var rendered: [CGFloat] = []
                let sampler = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { _ in
                    MainActor.assumeIsolated {
                        if let h = c.renderedGlassHeight() { rendered.append(h) }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    sampler.invalidate()
                    var distinct: [CGFloat] = []
                    for h in rendered where distinct.last.map({ abs($0 - h) > 0.5 }) ?? true { distinct.append(h) }
                    let jumps = zip(distinct, distinct.dropFirst()).map { abs($1 - $0) }
                    let total = abs((distinct.last ?? 0) - (distinct.first ?? 0))
                    print(String(format: "   lớp render: %d giá trị khác nhau, %.0f → %.0f pt, bước lớn nhất %.0f pt (%.0f%% quãng đường)",
                                 distinct.count, distinct.first ?? 0, distinct.last ?? 0, jumps.max() ?? 0,
                                 total > 0 ? (jumps.max() ?? 0) / total * 100 : 0))
                    print("   " + distinct.map { String(format: "%.0f", $0) }.joined(separator: " "))
                    fflush(stdout)
                }
                withAnimation(PopoverView.expand) { change() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    let hs = samples.map(\.h)
                    let span = (samples.last?.t ?? t0) - (samples.first?.t ?? t0)
                    let monotonic = zip(hs, hs.dropFirst()).allSatisfy { $0 <= $1 } || zip(hs, hs.dropFirst()).allSatisfy { $0 >= $1 }
                    let maxJump = zip(hs, hs.dropFirst()).map { abs($1 - $0) }.max() ?? 0
                    let total = abs((hs.last ?? 0) - (hs.first ?? 0))
                    print(String(format: "%@: %d khung, %.0f ms, %.0f → %.0f pt, bước lớn nhất %.0f pt (%.0f%%), đơn điệu=%@, mở=%@",
                                 name, hs.count, span * 1000, hs.first ?? 0, hs.last ?? 0, maxJump,
                                 total > 0 ? maxJump / total * 100 : 0, monotonic ? "có" : "không",
                                 layout.expandedDisplay.map(String.init) ?? "không"))
                    fflush(stdout)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { c.openOnExternalForTesting() }
        let ext = Shared.app.displays.first { !$0.isBuiltIn }?.id
        let mac = Shared.app.displays.first { $0.isBuiltIn }?.id
        step("Mở danh sách Kuycon", after: 2.0) { layout.expandedDisplay = ext }
        step("Chuyển sang màn tích hợp (accordion)", after: 3.2) { layout.expandedDisplay = mac }
        step("Đóng", after: 4.4) { layout.expandedDisplay = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.6) { exit(0) }
    }
}

extension DevTools {
    /// Vẽ icon menu bar phóng to 8× trên nền sáng và nền tối, cạnh cỡ thật 1× và 2×.
    static func menuBarPreview(to path: String) {
        let scale: CGFloat = 8, w: CGFloat = 18 * scale
        let size = NSSize(width: w * 2 + 120, height: w)
        let img = NSImage(size: size, flipped: true) { _ in
            for (i, (bg, fg)) in [(NSColor(white: 0.93, alpha: 1), NSColor.black), (NSColor(white: 0.16, alpha: 1), NSColor.white)].enumerated() {
                let x = CGFloat(i) * (w + 120)
                bg.setFill(); NSRect(x: x, y: 0, width: w + 120, height: w).fill()
                for (j, s) in [scale, 1, 2].enumerated() {
                    let ox = j == 0 ? x : x + w + 10 + CGFloat(j - 1) * 40
                    let oy: CGFloat = j == 0 ? 0 : 20
                    NSGraphicsContext.saveGraphicsState()
                    let t = NSAffineTransform(); t.translateX(by: ox, yBy: oy); t.scale(by: s); t.concat()
                    fg.set()
                    MenuBarIcon.drawTinted(fg)
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
            return true
        }
        if let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
            print("menubar preview → \(path)")
        }
    }
}

extension MenuBarIcon {
    static func drawTinted(_ color: NSColor) {
        // draw() dùng màu đen; vẽ vào lớp rồi tô màu để xem trên nền tối.
        NSGraphicsContext.current?.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        color.setFill()
        NSRect(x: 0, y: 0, width: 18, height: 18).fill(using: .sourceAtop)
        NSGraphicsContext.current?.cgContext.endTransparencyLayer()
    }
}

extension DevTools {
    /// Bật/tắt "Ngăn ngủ" qua AppState rồi đọc `pmset -g assertions` để xác nhận với hệ thống.
    static func sleepTest() {
        func assertions() -> String {
            let p = Process(); let pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["-g", "assertions"]
            p.standardOutput = pipe; try? p.run(); p.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return out.split(separator: "\n").filter { $0.contains("Lumina") }.joined(separator: "\n")
        }
        let app = Shared.app
        let before = app.preventSleep
        app.preventSleep = true
        let on = assertions()
        print("bật: " + (on.isEmpty ? "KHÔNG thấy assertion" : on.trimmingCharacters(in: .whitespaces)))
        app.preventSleep = false
        let off = assertions()
        print("tắt: " + (off.isEmpty ? "assertion đã gỡ" : "VẪN còn: \(off)"))
        app.preventSleep = before
        exit(!on.isEmpty && off.isEmpty ? 0 : 1)
    }
}

extension DevTools {
    /// Bấm thật vào mục Công cụ (gửi sự kiện chuột vào panel, qua hit-testing của SwiftUI):
    /// mở mục → tắt Ngăn ngủ bằng icon phát sáng → bật lại ở hàng trong danh sách → sổ bản đồ → đóng mục.
    /// Trả Ngăn ngủ về trạng thái ban đầu trước khi thoát.
    static func toolsClickTest() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        let app = Shared.app, layout = c.layout
        let before = app.preventSleep
        var failures = 0

        // Phần tử trợ năng của SwiftUI là lớp riêng: gọi động qua giao thức NSAccessibility.
        func elements(_ root: AnyObject) -> [AnyObject] {
            let kids = (root.accessibilityChildren?() ?? []).map { $0 as AnyObject }
            return kids + kids.flatMap(elements)
        }
        func find(_ label: String) -> AnyObject? {
            guard let view = c.panelContentView else { return nil }
            return elements(view).first {
                ($0.accessibilityLabel?() ?? nil) == label && !($0.isAccessibilityHidden?() ?? false)
            }
        }
        func click(_ label: String) -> Bool {
            guard let el = find(label), let window = c.panelContentView?.window else {
                print("✗ không thấy “\(label)”"); failures += 1; return false
            }
            guard let f = el.accessibilityFrame?() else { print("✗ “\(label)” không có khung"); failures += 1; return false }
            let p = window.convertPoint(fromScreen: NSPoint(x: f.midX, y: f.midY))
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil,
                                              eventNumber: 0, clickCount: 1, pressure: 1) {
                    window.sendEvent(e)
                }
            }
            return true
        }
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + name)
            if !ok { failures += 1 }
        }

        app.preventSleep = true
        var steps: [(Double, () -> Void)] = [
            (1.0, { c.openOnExternalForTesting() }),
            (2.0, { check("mục đóng lúc đầu, icon phát sáng hiện", !layout.toolsOpen && find("Tắt Ngăn ngủ") != nil)
                    _ = click("Công cụ") }),
            (2.8, { check("bấm tiêu đề → mục mở", layout.toolsOpen)
                    _ = click("Tắt Ngăn ngủ") }),
            (3.5, { check("bấm icon phát sáng → Ngăn ngủ tắt", !app.preventSleep)
                    check("icon phát sáng biến mất", find("Tắt Ngăn ngủ") == nil)
                    check("mục vẫn mở", layout.toolsOpen)
                    _ = click("Ngăn ngủ") }),
            (4.2, { check("bấm hàng Ngăn ngủ → bật lại", app.preventSleep)
                    check("icon phát sáng hiện lại", find("Tắt Ngăn ngủ") != nil)
                    _ = click("Sắp xếp màn hình") }),
            (5.0, { check("bấm hàng Sắp xếp → mở trang Sắp xếp", layout.arrangeOpen)
                    check("trang thay chỗ danh sách (không còn hàng Ngăn ngủ)", find("Ngăn ngủ") == nil)
                    check("trang có nút quay lại", find("Quay lại danh sách công cụ") != nil)
                    _ = click("Quay lại danh sách công cụ") }),
            (5.8, { check("bấm quay lại → về danh sách", layout.openTool == nil && find("Ngăn ngủ") != nil)
                    layout.expandedDisplay = CGMainDisplayID() }),
            (6.4, { check("mở danh sách chế độ → mục Công cụ tự đóng (accordion)", !layout.toolsOpen)
                    layout.expandedDisplay = nil
                    _ = click("Tắt Ngăn ngủ") }),
            (7.1, { check("icon phát sáng tắt được cả khi mục đang đóng", !app.preventSleep && !layout.toolsOpen)
                    app.preventSleep = before
                    withAnimation(PopoverView.expand) { layout.toolsOpen = true } }),
        ]
        // Xoay + HiDPI trên màn ngoài (có thật trên máy, đổi xong trả lại).
        let ext = { app.displays.first { !$0.isBuiltIn } }
        let extName = ext().map(ToolsSection.shortName) ?? "?"
        var end = 7.8
        if let e = ext(), e.canRotate, MonitorPanel.canRotateAtAll {
            let originalRotation = e.rotation
            steps += [
                (7.8, { _ = click("Xoay màn hình") }),
                (8.6, { check("bấm hàng Xoay → mở trang Xoay", layout.openTool == "rotate")
                        _ = click("Xoay \(extName) 90 độ") }),
                (11.8, { check("chọn 90° → màn xoay 90°", ext()?.rotation == 90)
                         check("xoay chờ xác nhận (tự hoàn tác 15 giây)", app.pending.map { $0.revert == .rotation(originalRotation) } ?? false)
                         check("icon phát sáng của Xoay hiện", find("Bỏ xoay màn hình") != nil)
                         _ = click("Bỏ xoay màn hình") }),
                (14.8, { check("bấm icon phát sáng → màn về 0°", ext()?.rotation == 0)
                         check("không còn chờ xác nhận", app.pending == nil)
                         check("icon phát sáng của Xoay biến mất", find("Bỏ xoay màn hình") == nil) }),
            ]
            end = 15.3
        }
        if let e = ext(), let target = ModeCatalog.hidpiCounterpart(e.modes, current: e.current, hidpi: !e.current.resolution.isHiDPI) {
            let wasHiDPI = e.current.resolution.isHiDPI
            steps += [
                (end, { _ = click("HiDPI \(extName)") }),
                (end + 3, { check("công tắc HiDPI → \(target.label) \(target.isHiDPI ? "HiDPI" : "thường")",
                                  ext()?.current.resolution == target)
                            check("đổi HiDPI chờ xác nhận", app.pending != nil)
                            app.revertPending() }),
                (end + 6, { check("hoàn tác → HiDPI trở lại như cũ", ext()?.current.resolution.isHiDPI == wasHiDPI) }),
            ]
            end += 6.5
        }
        if let e = ext(), e.canRotate, MonitorPanel.canRotateAtAll {
            steps += [
                (end, { _ = click("Xoay \(extName) 180 độ") }),
                (end + 3, { check("chọn 180° → màn xoay 180°", ext()?.rotation == 180) }),
                // Không bấm gì: hết 15 giây phải tự về góc cũ.
                (end + 19, { check("không xác nhận → tự hoàn tác về 0° sau 15 giây",
                                   ext()?.rotation == 0 && app.pending == nil) }),
            ]
            end += 19.5
        }
        // Tỉ lệ, màn chính, phản chiếu (cũng trên màn ngoài; trả lại như cũ).
        if let e = ext() {
            let originalBounds = e.bounds, originalRes = e.current.resolution
            let groups = ModeCatalog.aspectGroups(e.modes)
            if let g43 = groups.first(where: { $0.label == "4:3" }),
               let r43 = ModeCatalog.resolution(for: g43, modes: e.modes, current: e.current) {
                steps += [
                    (end, { _ = click("Tỉ lệ 4:3 \(e.name)") }),
                    (end + 3, { check("chọn tỉ lệ 4:3 → \(r43.label)", ext()?.current.resolution == r43)
                                app.revertPending() }),
                    (end + 6, { check("hoàn tác tỉ lệ → \(originalRes.label)", ext()?.current.resolution == originalRes) }),
                ]
                end += 6.5
            }
            var fromRight: CGFloat = 0
            func anchored(_ label: String) {
                let (ok, detail) = popoverAnchoredCheck(display: e.id, fromRight: fromRight)
                check("\(label): popover vẫn neo dưới icon (\(detail))", ok)
            }
            steps += [
                (end, { withAnimation(PopoverView.expand) { layout.toolsOpen = true; layout.openTool = "arrange" } }),
                (end + 1, { fromRight = popoverFromRight(display: e.id) ?? 0
                            _ = click("Màn chính \(extName)") }),
                (end + 4, { check("chọn màn chính → \(extName) là màn chính", ext()?.isMain == true)
                            check("popover vẫn mở sau khi đổi màn chính", c.isShown)
                            anchored("màn chính \(extName)")
                            _ = click("Màn chính Tích hợp") }),
                (end + 7, { check("đổi lại → màn tích hợp là màn chính", app.displays.first(where: \.isMain)?.isBuiltIn == true)
                            anchored("màn chính Tích hợp")
                            check("vị trí màn ngoài như cũ \(originalBounds)", ext()?.bounds == originalBounds)
                            _ = click("Quay lại danh sách công cụ") }),
                (end + 8, { _ = click("Phản chiếu màn hình") }),
                (end + 13, { check("bật phản chiếu", app.isMirroring)
                             check("icon phát sáng của Phản chiếu hiện", find("Tắt phản chiếu") != nil)
                             _ = click("Tắt phản chiếu") }),
                (end + 19, { check("bấm icon phát sáng → tắt phản chiếu (mở rộng)", !app.isMirroring)
                             check("màn ngoài về vị trí cũ (\(ext()?.bounds ?? .zero))", ext()?.bounds == originalBounds)
                             check("màn ngoài về độ phân giải cũ (\(ext()?.current.resolution.label ?? "?"))",
                                   ext()?.current.resolution == originalRes) }),
            ]
            end += 19.5
        }
        steps.append((end, {
            // Dọn: dù bước nào hỏng cũng trả màn về như cũ trước khi thoát.
            if app.isMirroring { app.setMirroring(false) }
            if app.pending != nil { app.revertPending() }
            if let mac = app.displays.first(where: \.isBuiltIn), !mac.isMain { app.makeMain(mac) }
            if let e = ext(), e.rotation != 0 { try? MonitorPanel.setRotation(e.id, degrees: 0) }
            app.preventSleep = before
        }))
        steps.append((end + 4, {
            print(failures == 0 ? "TẤT CẢ ĐẠT" : "\(failures) lỗi")
            exit(failures == 0 ? 0 : 1)
        }))
        for (t, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { step() } }
        }
    }
}

extension DevTools {
    // MARK: Trợ năng — tìm và bấm phần tử theo nhãn trong một view

    static func axElements(_ root: AnyObject) -> [AnyObject] {
        let kids = (root.accessibilityChildren?() ?? []).map { $0 as AnyObject }
        return kids + kids.flatMap(axElements)
    }

    static func axFind(_ label: String, in view: NSView?) -> AnyObject? {
        guard let view else { return nil }
        return axElements(view).first {
            ($0.accessibilityLabel?() ?? nil) == label && !($0.isAccessibilityHidden?() ?? false)
        }
    }

    static func axValue(_ label: String, in view: NSView?) -> String? {
        // Giá trị có thể là chữ (hàng công cụ) hoặc số (công tắc): đọc kiểu Any rồi mới đổi ra chữ.
        guard let el = axFind(label, in: view) as? NSObject,
              let value = el.value(forKey: "accessibilityValue") else { return nil }
        return "\(value)"
    }

    /// Nhấn qua trợ năng (như VoiceOver): dùng cho điều khiển gốc trong Form, nơi bấm vào chữ của
    /// dòng không bật/tắt công tắc.
    @discardableResult
    static func axPress(_ label: String, in view: NSView?) -> Bool {
        guard let el = axFind(label, in: view) else { print("✗ không thấy “\(label)”"); return false }
        view?.window?.makeKey()
        return el.accessibilityPerformPress?() ?? false
    }

    /// Gửi chuột xuống/lên vào giữa phần tử — đi qua hit-testing thật của SwiftUI.
    @discardableResult
    static func axClick(_ label: String, in view: NSView?) -> Bool {
        guard let el = axFind(label, in: view), let window = view?.window, let f = el.accessibilityFrame?() else {
            print("✗ không thấy “\(label)”")
            return false
        }
        // Như người dùng: bấm icon menu bar / bấm vào cửa sổ trước thì nó mới là cửa sổ chính.
        if !window.isKeyWindow { window.makeKey() }
        let p = window.convertPoint(fromScreen: NSPoint(x: f.midX, y: f.midY))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil,
                                          eventNumber: 0, clickCount: 1, pressure: 1) {
                window.sendEvent(e)
            }
        }
        return true
    }

    /// Popover và cửa sổ cùng mở; bấm ở bên này rồi kiểm tra bên kia cập nhật theo (đồng bộ).
    static func windowSyncTest() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        let app = Shared.app
        let beforeSleep = app.preventSleep
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + name)
            if !ok { failures += 1 }
        }
        let win = { MainWindowController.shared.windowContentView }
        let pop = { c.panelContentView }
        guard let ext = app.displays.first(where: { !$0.isBuiltIn }) else { print("cần màn ngoài"); exit(2) }
        let name = ext.name

        let steps: [(Double, () -> Void)] = [
            (1.0, { MainWindowController.shared.show()
                    c.openOnExternalForTesting()
                    c.layout.toolsOpen = true }),
            (2.5, {
                    check("cửa sổ mở khi chạy", MainWindowController.shared.isVisible)
                    MainWindowController.shared.nav.selection = .display(ext.id) }),
            (3.0, { c.openOnExternalForTesting(); c.layout.toolsOpen = true; c.layout.openTool = "rotate" }),
            (4.0, { axClick("Xoay \(name) 90 độ", in: pop()) }),
            (7.0, { check("xoay từ popover → màn xoay 90°", app.displays.first { $0.id == ext.id }?.rotation == 90)
                    check("cửa sổ cập nhật: Xoay = “\(axValue("Xoay \(name) (cửa sổ)", in: win()) ?? "nil")”",
                          axValue("Xoay \(name) (cửa sổ)", in: win())?.contains("90") == true)
                    check("thanh “Giữ…?” hiện ở cả popover và cửa sổ",
                          axFind("Hoàn tác", in: pop()) != nil && axFind("Hoàn tác", in: win()) != nil)
                    axPress("Hoàn tác", in: win()) }),
            (10.0, { check("hoàn tác từ cửa sổ → màn về 0°", app.displays.first { $0.id == ext.id }?.rotation == 0)
                     check("thanh “Giữ…?” ở popover biến mất theo", axFind("Hoàn tác", in: pop()) == nil)
                     app.preventSleep = true
                     MainWindowController.shared.nav.selection = .tools
                     c.layout.openTool = nil      // về danh sách công cụ (trang Xoay đang thay chỗ nó)
                     c.openOnExternalForTesting() }),
            (11.0, { axClick("Ngăn ngủ", in: pop()) }),
            (12.0, { check("tắt Ngăn ngủ từ popover", !app.preventSleep)
                     check("cửa sổ cập nhật: công tắc Ngăn ngủ = \(axValue("Ngăn ngủ", in: win()) ?? "nil")",
                           axValue("Ngăn ngủ", in: win()) == "0")
                     axPress("Ngăn ngủ", in: win()) }),
            (13.0, { check("bật Ngăn ngủ từ cửa sổ", app.preventSleep)
                     check("popover hiện icon phát sáng theo", axFind("Tắt Ngăn ngủ", in: pop()) != nil) }),
            (13.6, {
                if app.pending != nil { app.revertPending() }
                if let e = app.displays.first(where: { $0.id == ext.id }), e.rotation != 0 { try? MonitorPanel.setRotation(e.id, degrees: 0) }
                app.preventSleep = beforeSleep
                MainWindowController.shared.close()
            }),
            (14.6, { check("đóng cửa sổ → app trở lại chạy nền (không Dock)", NSApp.activationPolicy() == .accessory)
                     print(failures == 0 ? "TẤT CẢ ĐẠT" : "\(failures) lỗi")
                     exit(failures == 0 ? 0 : 1) }),
        ]
        for (t, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { step() } }
        }
    }
}

extension DevTools {
    /// Chụp cửa sổ Lumina ra PNG: `--window-snapshot <file> [display|tools|general]`.
    static func windowSnapshot(to path: String, pane: String) {
        let app = Shared.app
        MainWindowController.shared.show()
        switch pane {
        case "tools": MainWindowController.shared.nav.selection = .tools
        case "general": MainWindowController.shared.nav.selection = .general
        case "builtin": MainWindowController.shared.nav.selection = app.displays.first { $0.isBuiltIn }.map { .display($0.id) }
        default: MainWindowController.shared.nav.selection = app.displays.first { !$0.isBuiltIn }.map { .display($0.id) }
        }
        if let h = ProcessInfo.processInfo.environment["SNAPSHOT_HEIGHT"].flatMap(Double.init) {
            let w = ProcessInfo.processInfo.environment["SNAPSHOT_WIDTH"].flatMap(Double.init) ?? 1180
            MainWindowController.shared.setContentSizeForSnapshot(NSSize(width: w, height: h))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let view = MainWindowController.shared.windowContentView?.superview ?? MainWindowController.shared.windowContentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            print("window → \(path)")
            exit(0)
        }
    }
}

extension DevTools {
    /// Popover trên màn tích hợp (thấp nhất) với mục Công cụ + bản đồ mở: tấm kính phải nằm trọn trong màn.
    static func fitTest() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        guard let mac = NSScreen.screens.first(where: { $0.displayID.map { CGDisplayIsBuiltin($0) != 0 } == true }) else { exit(2) }
        // Chiều cao tối đa nếu popover neo dưới menu bar của màn tích hợp.
        let limit = mac.visibleFrame.height - PopoverPlacement.gap - PopoverPlacement.margin
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            c.openOnExternalForTesting()
            c.layout.maxHeight = limit
            c.layout.toolsOpen = true
            c.layout.openTool = "arrange"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            let h = c.renderedGlassHeight() ?? .infinity
            print("giới hạn màn tích hợp \(Int(limit)) pt · kính \(Int(h)) pt · ngân sách danh sách công cụ \(Int(c.layout.toolsBudget)) pt")
            let fits = h <= limit + 0.5
            print(fits ? "✓ popover vừa màn tích hợp, danh sách công cụ tự cuộn" : "✗ popover cao hơn màn tích hợp")
            exit(fits ? 0 : 1)
        }
    }
}

extension DevTools {
    /// Đồng bộ độ sáng trên màn thật: bật bằng cú bấm, đổi độ sáng màn tích hợp từ ngoài Lumina
    /// (như phím độ sáng), đọc ngược độ sáng phần cứng của màn ngoài qua DDC, thử bù và tắt nhanh.
    static func syncTest() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        let app = Shared.app
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + name)
            if !ok { failures += 1 }
        }
        guard let mac = app.displays.first(where: \.isBuiltIn), let ext = app.displays.first(where: { !$0.isBuiltIn }) else {
            print("cần màn tích hợp + màn ngoài"); exit(2)
        }
        let beforeSync = app.brightnessSync
        let beforeProfiles = app.nitsProfiles
        var macBefore = 0.0, extBefore = 0.0, macHardwareBefore = 0.5
        let pop = { c.panelContentView }
        /// Như bấm phím độ sáng của macOS / Control Center: đổi phần cứng màn tích hợp không qua Lumina.
        func setMacOutsideLumina(_ hw: Double) { _ = PrivateAPI.displayServicesSetBrightness?(mac.id, Float(hw)) }
        func combined(_ hw: Double) -> Double { CombinedBrightness.apple.value(hardware: hw, software: 1) }
        func expectedExt(_ macValue: Double) -> Double {
            BrightnessSync.target(sourceValue: macValue, source: app.model(for: mac), target: app.model(for: ext))
        }
        func readExt(_ done: @escaping (BrightnessState?) -> Void) {
            Task { @MainActor in
                let s = await app.brightnessService.read(ext)
                done(s.kind == .hardware ? s : nil)
            }
        }

        let steps: [(Double, () -> Void)] = [
            (1.5, { macBefore = app.brightness[mac.id]?.value ?? 0.5
                    extBefore = app.brightness[ext.id]?.value ?? 0.5
                    macHardwareBefore = app.brightnessService.systemBrightness(mac.id) ?? 0.5
                    app.brightnessSync = false
                    c.openOnExternalForTesting()
                    c.layout.toolsOpen = true }),
            (2.5, { axClick("Đồng bộ độ sáng", in: pop()) }),
            (4.5, { check("bấm hàng Đồng bộ → bật", app.brightnessSync)
                    let want = expectedExt(app.brightness[mac.id]?.value ?? 0)
                    let got = app.brightness[ext.id]?.value ?? -1
                    check(String(format: "Kuycon theo nit của MacBook: %.1f%% (cần %.1f%%) · MacBook ≈ %.0f nit, Kuycon ≈ %.0f nit",
                                 got * 100, want * 100, app.nits(for: mac) ?? 0, app.nits(for: ext) ?? 0), abs(got - want) < 0.01)
                    check("icon phát sáng của Đồng bộ hiện", axFind("Tắt đồng bộ độ sáng", in: pop()) != nil)
                    setMacOutsideLumina(max(macHardwareBefore - 0.2, 0.15)) }),
            (6.5, { let m = app.brightness[mac.id]?.value ?? -1
                    let want = combined(max(macHardwareBefore - 0.2, 0.15))
                    check(String(format: "Lumina thấy MacBook đổi từ ngoài → thanh %.1f%% (cần %.1f%%)", m * 100, want * 100), abs(m - want) < 0.01)
                    let wantExt = CombinedBrightness.ddc.split(expectedExt(m)).hardware
                    readExt { s in
                        check(String(format: "đèn nền Kuycon thật (đọc DDC) = %.0f%%, cần %.0f%%", (s?.hardware ?? -1) * 100, wantExt * 100),
                              s.map { abs($0.hardware - wantExt) < 0.02 } ?? false)
                    } }),
            (8.0, { // Kéo Kuycon sáng hơn cho khớp mắt → thành mức bù.
                    let k = (app.brightness[ext.id]?.value ?? 0) + 0.05
                    app.setBrightness(k, for: ext)
                    check(String(format: "kéo Kuycon trong lúc đồng bộ → nhớ bù %+.0f%%", (app.profile(for: ext).ratio - 1) * 100),
                          app.profile(for: ext).ratio > 1.01)
                    setMacOutsideLumina(macHardwareBefore) }),
            (10.0, { let want = expectedExt(app.brightness[mac.id]?.value ?? 0)
                     check("đổi MacBook lần nữa → Kuycon vẫn giữ mức bù", abs((app.brightness[ext.id]?.value ?? -1) - want) < 0.01)
                     app.updateProfile(ext) { $0.ratio = 1 }
                     check("màn MacBook nhận là XDR: tối đa \(Int(app.profile(for: mac).maxNits)) nit", app.profile(for: mac).maxNits == 600)
                     setMacOutsideLumina(1) }),
            (12.0, { let m = app.brightness[mac.id]?.value ?? -1
                     check(String(format: "MacBook kéo hết 100%% (≈ %.0f nit), không bị giữ lại", app.nits(for: mac) ?? 0), m > 0.995)
                     // Theo hồ sơ nit đang lưu của người dùng (mặc định Kuycon 500 nit < 600 nit của MacBook).
                     let extMax = app.model(for: ext).maxNits
                     let row = axValue("Đồng bộ độ sáng", in: pop()) ?? "nil"
                     if extMax < 600 {
                         check(String(format: "Kuycon (tối đa %.0f nit) đứng ở tối đa, ghi “kịch max”", extMax),
                               (app.brightness[ext.id]?.value ?? 0) > 0.995 && app.syncLimit(for: ext) == .atMax)
                         check("hàng Đồng bộ ghi “\(row)”", row.contains("kịch \(Int(extMax))"))
                     } else {
                         let want = expectedExt(1)
                         check(String(format: "Kuycon (tối đa %.0f nit) theo được 600 nit: thanh %.3f (cần %.3f), không “kịch”",
                                      extMax, app.brightness[ext.id]?.value ?? -1, want),
                               abs((app.brightness[ext.id]?.value ?? -1) - want) < 0.01 && app.syncLimit(for: ext) == .none && !row.contains("kịch"))
                     }
                     // Kéo Kuycon lên hết cỡ: chỉ là "sáng nhất", không phải bù.
                     app.setBrightness(1, for: ext)
                     check("kéo Kuycon tới max không lưu bù", app.profile(for: ext).ratio == 1)
                     // Kéo MacBook xuống đoạn làm tối phần mềm (dưới 25% của thanh).
                     app.setBrightness(0.15, for: mac) }),
            (14.0, { let s = app.brightness[mac.id]
                     let hw = app.brightnessService.systemBrightness(mac.id) ?? -1
                     check(String(format: "MacBook 15%%: đèn nền đứng ở %.3f, làm tối phần mềm %.3f (BetterDisplay: 0,01 / 0,592)",
                                  hw, s?.software ?? -1), abs(hw - 0.01) < 0.002 && abs((s?.software ?? 0) - 0.592) < 0.002)
                     check("đồng bộ 3 lần/giây không tự bỏ lớp làm tối của MacBook", s?.isDimmedInSoftware == true && abs((s?.value ?? 0) - 0.15) < 1e-6)
                     let e = app.brightness[ext.id]
                     check(String(format: "Kuycon tối hơn đèn nền thấp nhất → làm tối phần mềm: thanh %.1f%%, ≈ %.2f nit (MacBook ≈ %.2f)",
                                  (e?.value ?? -1) * 100, app.nits(for: ext) ?? -1, app.nits(for: mac) ?? -1),
                           (e?.value ?? 1) < 0.5 && abs((app.nits(for: ext) ?? 0) - (app.nits(for: mac) ?? 9)) < 0.05)
                     check("không còn “tối nhất”: Kuycon vẫn theo kịp", app.syncLimit(for: ext) == .none)
                     // Đọc xong mới đổi MacBook: đổi trước thì đồng bộ kéo Kuycon lên trước khi lệnh đọc kịp chạy.
                     readExt { s in
                         check(String(format: "đèn nền Kuycon thật (đọc DDC) ở 0: đọc được %.3f", s?.hardware ?? -1),
                               s.map { $0.hardware < 0.005 } ?? false)
                         setMacOutsideLumina(macHardwareBefore)
                     } }),
            (16.0, { let s = app.brightness[mac.id]
                     check(String(format: "macOS đổi MacBook từ ngoài → bỏ lớp làm tối, thanh %.1f%%", (s?.value ?? -1) * 100),
                           s?.isDimmedInSoftware == false && abs((s?.value ?? 0) - combined(macHardwareBefore)) < 0.01)
                     axClick("Tắt đồng bộ độ sáng", in: pop()) }),
            (17.0, { check("bấm icon phát sáng → tắt đồng bộ", !app.brightnessSync)
                     // Dọn: trả độ sáng, hồ sơ nit và trạng thái đồng bộ như cũ.
                     for (key, _) in app.nitsProfiles where beforeProfiles[key] == nil {
                         if let d = app.displays.first(where: { $0.identity.key == key }) { app.resetProfile(d) }
                     }
                     app.setBrightness(macBefore, for: mac)
                     app.setBrightness(extBefore, for: ext)
                     app.brightnessSync = beforeSync }),
            (18.5, { print(failures == 0 ? "TẤT CẢ ĐẠT" : "\(failures) lỗi")
                     exit(failures == 0 ? 0 : 1) }),
        ]
        for (t, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { step() } }
        }
    }

    /// Tăng sáng vượt 100% và nhớ mức gamma qua lần mở app, trên màn tích hợp XDR thật: nấc dừng ở 100%,
    /// đèn nền thật (IOMFBBrightnessLevel), khoảng EDR, ô EDR bật/tắt; giả lập mở lại app để kiểm tra khôi phục
    /// làm tối và tăng sáng, và không khôi phục khi phần cứng đã đổi. Trả mọi thứ như cũ.
    static func boostTest() {
        let app = Shared.app
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + name)
            if !ok { failures += 1 }
        }
        guard let mac = app.displays.first(where: \.isBuiltIn), let cap = app.boostCapability(mac) else {
            print("cần màn tích hợp có EDR (XDR)"); exit(2)
        }
        let wasOn = app.isBoostOn(mac)
        var before = 0.5
        func state() -> BrightnessState? { app.brightness[mac.id] }
        func press(_ up: Bool) -> Bool {
            let at = CGPoint(x: mac.bounds.midX, y: mac.bounds.midY)
            guard let down = BrightnessKeyService.syntheticEvent(up: up, down: true, at: at),
                  let release = BrightnessKeyService.syntheticEvent(up: up, down: false, at: at) else { return false }
            let a = app.keyService.handle(down)
            let b = app.keyService.handle(release)
            return a && b
        }
        /// Đèn nền thật của màn tích hợp (nit, số cố định 16.16 trong IORegistry). Màn ngoài cũng có
        /// IOMobileFramebufferShim nhưng luôn ghi 1 nit, nên lấy số lớn nhất.
        func backlight() -> Double {
            var it: io_iterator_t = 0
            var out = -1.0
            IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferShim"), &it)
            while case let e = IOIteratorNext(it), e != 0 {
                if let v = IORegistryEntryCreateCFProperty(e, "IOMFBBrightnessLevel" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? NSNumber, v.int64Value > 0, v.int64Value < Int64(UInt32.max) {
                    out = max(out, Double(v.int64Value) / 65536)
                }
                IOObjectRelease(e)
            }
            IOObjectRelease(it)
            return out
        }
        func headroom() -> Double {
            Double(NSScreen.screens.first { $0.displayID == mac.id }?.maximumExtendedDynamicRangeColorComponentValue ?? 1)
        }
        func gammaTop() -> Double {
            var r = [CGGammaValue](repeating: 0, count: 1024), g = r, b = r
            var n: UInt32 = 0
            guard CGGetDisplayTransferByTable(mac.id, 1024, &r, &g, &b, &n) == .success, n > 0 else { return -1 }
            return Double(r[Int(n) - 1])
        }
        func hw() -> Double { app.brightnessService.systemBrightness(mac.id) ?? -1 }
        func edrOn() -> Bool { app.brightnessService.edr.active.contains(mac.id) }
        var neutral = 0.0

        print(String(format: "tăng sáng tối đa ×%.3f (macOS: %@)", cap,
                     PrivateAPI.builtInMaxNits.map { String(format: "%.0f → %.0f nit", $0.sdr, $0.extended) } ?? "không đọc được"))
        let steps: [(Double, () -> Void)] = [
            (1.0, { before = state()?.value ?? 0.5
                    if wasOn { app.setBoost(false, for: mac) }
                    before = state()?.value ?? 0.5
                    app.setBoost(true, for: mac)
                    guard let s = state(), let boost = s.boost else { check("bật tăng sáng → thanh kéo dài", false); return }
                    neutral = boost.neutralPosition
                    check(String(format: "bật tăng sáng → mốc 100%% ở vị trí %.4f, độ sáng giữ nguyên (%.3f ≈ %.3f)",
                                 neutral, s.value * boost.extent, before), abs(s.value * boost.extent - before) < 1e-6 && !s.isBoosted)
                    app.setBrightness(neutral, for: mac)
                    check(String(format: "ở 100%%: đèn nền %.3f, không tăng sáng, không có ô EDR", hw()),
                          abs(hw() - 1) < 0.002 && state()?.isBoosted == false && !edrOn())
                    check("F2 từ 100% → Lumina nhận", press(true))
                    let f = state()?.factor ?? 0
                    check(String(format: "lên 1 ô (0,875) → tăng sáng ×%.3f, ô EDR bật, OSD “%@”", f, app.osd.text),
                          abs((state()?.value ?? 0) - 0.875) < 1e-9 && f > 1.1 && edrOn() && app.osd.isBoosted
                          && (state()?.percent() ?? 0) > 100) }),
            (3.0, { let f = state()?.factor ?? 0
                    check(String(format: "khoảng EDR %.2f ≥ ×%.3f", headroom(), f), headroom() >= f)
                    check(String(format: "đèn nền thật %.0f nit > mức SDR 600", backlight()), backlight() > 630)
                    check(String(format: "DisplayServices vẫn báo %.3f: đồng bộ 3 lần/giây không tự tắt tăng sáng", hw()),
                          abs(hw() - 1) < 0.002 && !app.reconcileSystemBrightness(mac) && state()?.isBoosted == true)
                    app.setBrightness(1, for: mac) }),
            (5.5, { let f = state()?.factor ?? 0
                    check(String(format: "kéo hết thanh → ×%.3f (tối đa ×%.3f), đèn nền thật %.0f nit", f, cap, backlight()),
                          abs(f - cap) < 1e-6 && backlight() > 900)
                    _ = press(false); _ = press(false)
                    let mid = state()?.value ?? 0
                    _ = press(false)
                    check(String(format: "F1 ba lần: 1 → 0,9375 → 0,875 (%.4f) → dừng đúng 100%% (%.4f)", mid, state()?.value ?? -1),
                          abs(mid - 0.875) < 1e-9 && abs((state()?.value ?? 0) - neutral) < 1e-9)
                    check("ở 100%: tắt ô EDR, bỏ tăng sáng, bảng gamma về gốc", !edrOn() && state()?.isBoosted == false
                          && abs(gammaTop() - 1) < 0.002)
                    app.setBrightness(1, for: mac)
                    app.simulateRelaunchForTesting() }),
            (7.5, { let f = state()?.factor ?? 0
                    check(String(format: "mở lại app → khôi phục tăng sáng ×%.3f, ô EDR bật lại", f), abs(f - cap) < 1e-3 && edrOn())
                    app.setBrightness(0.1 * neutral, for: mac)   // = thanh thường 10%: làm tối phần mềm
                    app.simulateRelaunchForTesting() }),
            (9.0, { let s = state()
                    check(String(format: "mở lại app → khôi phục làm tối %.3f (BetterDisplay 10%%: 0,388), bảng gamma nhân %.3f",
                                 s?.software ?? -1, gammaTop()),
                          abs((s?.software ?? 0) - 0.388) < 0.002 && abs(gammaTop() - (s?.software ?? -9)) < 0.005)
                    // Trong lúc "tắt app", macOS đổi độ sáng: lần mở sau không áp lại mức làm tối cũ.
                    app.brightnessService.restoreGamma()
                    _ = PrivateAPI.displayServicesSetBrightness?(mac.id, 0.5)
                    app.simulateRelaunchForTesting() }),
            (10.5, { let s = state()
                     check(String(format: "macOS đã đổi phần cứng (%.2f) → không áp lại làm tối cũ", hw()),
                           s?.isDimmedInSoftware == false && abs(gammaTop() - 1) < 0.002)
                     // Dọn: tắt tăng sáng nếu trước đó tắt, trả độ sáng cũ.
                     app.setBoost(false, for: mac)
                     app.setBrightness(before, for: mac)
                     if wasOn { app.setBoost(true, for: mac) } }),
            (12.0, { check("dọn xong: không còn ô EDR, bảng gamma gốc", !edrOn() && abs(gammaTop() - 1) < 0.002)
                     print(failures == 0 ? "TẤT CẢ ĐẠT" : "\(failures) lỗi")
                     exit(failures == 0 ? 0 : 1) }),
        ]
        for (t, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { step() } }
        }
    }

    /// Phím độ sáng theo màn dưới con trỏ: đưa sự kiện phím giả (giống hệt bàn phím) qua đúng hàm xử lý của
    /// event tap, đặt con trỏ giả ở giữa từng màn. Kiểm tra màn nào đổi, bước nhảy, OSD hiện trên màn nào,
    /// đèn nền thật (đọc DDC/DisplayServices) và bảng gamma khi làm tối thêm. Trả mọi thứ như cũ.
    static func keysTest() {
        let app = Shared.app
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + name)
            if !ok { failures += 1 }
        }
        guard let mac = app.displays.first(where: \.isBuiltIn), let ext = app.displays.first(where: { !$0.isBuiltIn }) else {
            print("cần màn tích hợp + màn ngoài"); exit(2)
        }
        let beforeSync = app.brightnessSync
        var macBefore = 0.5, extBefore = 0.5
        var gammaBase: [CGDirectDisplayID: Double] = [:]
        func value(_ d: DisplaySnapshot) -> Double { app.brightness[d.id]?.value ?? -1 }
        func press(_ up: Bool, on d: DisplaySnapshot, _ flags: NSEvent.ModifierFlags = []) -> Bool {
            let at = CGPoint(x: d.bounds.midX, y: d.bounds.midY)
            guard let down = BrightnessKeyService.syntheticEvent(up: up, down: true, at: at, flags: flags),
                  let release = BrightnessKeyService.syntheticEvent(up: up, down: false, at: at, flags: flags) else { return false }
            let a = app.keyService.handle(down)
            let b = app.keyService.handle(release)
            return a && b
        }
        /// Giá trị cuối của bảng gamma đỏ (đầu ra ứng với trắng).
        func gammaTop(_ id: CGDirectDisplayID) -> Double {
            var r = [CGGammaValue](repeating: 0, count: 1024), g = r, b = r
            var n: UInt32 = 0
            guard CGGetDisplayTransferByTable(id, 1024, &r, &g, &b, &n) == .success, n > 0 else { return -1 }
            return Double(r[Int(n) - 1])
        }
        func gammaScale(_ d: DisplaySnapshot) -> Double { gammaTop(d.id) / (gammaBase[d.id] ?? 1) }
        func near(_ a: Double, _ b: Double, _ tol: Double = 0.003) -> Bool { abs(a - b) < tol }
        func onScreen(_ d: DisplaySnapshot) -> Bool {
            guard let f = app.osd.frame, app.osd.isVisible, app.osd.shownOn == d.id,
                  let screen = NSScreen.screens.first(where: {
                      ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == d.id }) else { return false }
            return screen.frame.contains(f)
        }

        /// Độ lệch của dải OSD so với chỗ đúng: mép trên trùng mép màn, tâm ở giữa tai thỏ (hoặc giữa màn).
        func osdOffset(_ d: DisplaySnapshot) -> Double {
            guard let f = app.osd.frame, let s = NSScreen.screens.first(where: { $0.displayID == d.id }) else { return 99 }
            let notch = BrightnessOSD.notchWidth(s)
            let center = notch > 0 ? s.frame.minX + (s.auxiliaryTopLeftArea?.width ?? 0) + notch / 2 : s.frame.midX
            return Double(abs(f.maxY - s.frame.maxY) + abs(f.midX - center))
        }
        func saveOSD(_ name: String) {
            guard let dir = ProcessInfo.processInfo.environment["LUMINA_OSD_PNG_DIR"], let png = app.osd.snapshotPNG() else { return }
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        }
        print("event tap thật: " + (app.keyService.isActive ? "đang giữ phím (đã có quyền Trợ năng)" : "chưa có quyền Trợ năng"))
        let steps: [(Double, () -> Void)] = [
            (1.0, { macBefore = value(mac); extBefore = value(ext)
                    // Như BrightnessService: bảng đang bị app khác làm tối thì Lumina nhân trên đường thẳng chuẩn.
                    gammaBase = [mac.id: gammaTop(mac.id), ext.id: gammaTop(ext.id)].mapValues { $0 >= 0.97 ? $0 : 1 }
                    if BetterDisplayCheck.isRunning { print("⚠︎ BetterDisplay đang chạy: nó có thể đồng bộ nhóm, đổi màn giữa chừng") }
                    app.brightnessSync = false
                    app.setBrightness(0.5, for: mac)
                    app.setBrightness(0.75, for: ext) }),
            (2.0, { check("chuột trên Kuycon, F1 → Lumina nhận (macOS không thấy)", press(false, on: ext))
                    check(String(format: "Kuycon xuống đúng 1 ô: %.4f (cần 0,6875)", value(ext)), near(value(ext), 0.6875, 1e-9))
                    check("MacBook đứng yên", near(value(mac), 0.5, 1e-9))
                    // Như BetterDisplay + Alcove: dải luôn ở tai thỏ màn MacBook, icon cho biết màn nào vừa chỉnh.
                    check("chỉnh Kuycon → dải hiện ở tai thỏ MacBook, icon màn ngoài", onScreen(mac) && app.osd.symbol == "display")
                    check(String(format: "dải chạm mép trên, giữa tai thỏ (lệch %.1f)", osdOffset(mac)), osdOffset(mac) < 1)
                    check("chuột trên MacBook, Shift + Option + F2 → bước ¼ ô", press(true, on: mac, [.shift, .option]))
                    check(String(format: "MacBook %.6f (cần 0,515625)", value(mac)), near(value(mac), 0.515625, 1e-9))
                    check("Kuycon đứng yên", near(value(ext), 0.6875, 1e-9))
                    check("chỉnh MacBook → vẫn ở tai thỏ, icon mặt trời", onScreen(mac) && app.osd.symbol == "sun.max.fill")
                    check("Option + F1 để macOS mở Cài đặt Màn hình", !press(false, on: mac, [.option]) && near(value(mac), 0.515625, 1e-9))
                    // Xuống đoạn làm tối phần mềm trên cả hai màn.
                    app.setBrightness(0.5, for: ext)
                    app.setBrightness(0.25, for: mac)
                    _ = press(false, on: ext)
                    _ = press(false, on: mac) }),
            (2.6, { saveOSD("osd-macbook-toi-them.png") }),
            (3.0, { let e = app.brightness[ext.id], m = app.brightness[mac.id]
                    check(String(format: "Kuycon 43,75%%: đèn nền 0, làm tối %.3f (BetterDisplay: 0 / 0,875)", e?.software ?? -1),
                          near(e?.hardware ?? -1, 0) && near(e?.software ?? -1, 0.875))
                    check(String(format: "bảng gamma Kuycon thật nhân %.3f", gammaScale(ext)), near(gammaScale(ext), 0.875, 0.005))
                    let hw = app.brightnessService.systemBrightness(mac.id) ?? -1
                    check(String(format: "MacBook 18,75%%: đèn nền %.3f, làm tối %.3f (BetterDisplay: 0,01 / 0,745)", hw, m?.software ?? -1),
                          near(hw, 0.01) && near(m?.software ?? -1, 0.745))
                    check(String(format: "bảng gamma MacBook thật nhân %.3f", gammaScale(mac)), near(gammaScale(mac), 0.745, 0.005))
                    check("OSD ghi “tối thêm”", app.osd.isVisible && app.osd.isDimmed)
                    _ = press(true, on: ext)
                    _ = press(true, on: mac) }),
            (4.5, { check(String(format: "F2 trở lại 50%% / 25%% → bỏ làm tối, bảng gamma về gốc (%.3f, %.3f)", gammaScale(ext), gammaScale(mac)),
                          near(gammaScale(ext), 1, 0.002) && near(gammaScale(mac), 1, 0.002)
                          && app.brightness[ext.id]?.isDimmedInSoftware == false && app.brightness[mac.id]?.isDimmedInSoftware == false)
                    Task { @MainActor in
                        let s = await app.brightnessService.read(ext)
                        check(String(format: "đọc DDC Kuycon thật: đèn nền %.0f%% (cần 0)", s.hardware * 100), s.kind == .hardware && s.hardware < 0.005)
                    } }),
            (5.5, { // Đang đồng bộ: phím trên màn phụ chỉnh màn chuẩn, mọi màn cùng đi.
                    app.brightnessSync = true
                    let source = value(mac)
                    check("đồng bộ bật, chuột trên Kuycon, F2 → Lumina nhận", press(true, on: ext))
                    check(String(format: "màn chuẩn (MacBook) lên 1 ô: %.4f → %.4f", source, value(mac)),
                          near(value(mac), BrightnessStep.next(source, up: true, fine: false), 1e-9))
                    check("Kuycon theo nit của MacBook", near(value(ext), BrightnessSync.target(
                        sourceValue: value(mac), source: app.model(for: mac), target: app.model(for: ext)), 0.003))
                    check("đồng bộ, chuột trên Kuycon → dải ở tai thỏ, icon màn ngoài", onScreen(mac) && app.osd.symbol == "display") }),
            (6.0, { saveOSD("osd-kuycon.png") }),
            (6.5, { app.brightnessSync = beforeSync
                    app.setBrightness(macBefore, for: mac)
                    app.setBrightness(extBefore, for: ext) }),
            (8.0, { check("OSD tự ẩn", !app.osd.isVisible)
                    check(String(format: "trả độ sáng như cũ (%.0f%%, %.0f%%)", value(mac) * 100, value(ext) * 100),
                          near(value(mac), macBefore, 0.01) && near(value(ext), extBefore, 0.01))
                    print(failures == 0 ? "TẤT CẢ ĐẠT" : "\(failures) lỗi")
                    exit(failures == 0 ? 0 : 1) }),
        ]
        for (t, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { step() } }
        }
    }
}

extension DevTools {
    /// HDR + màu trên màn ngoài thật: bật HDR từ popover → cửa sổ hiện theo, tắt từ cửa sổ → popover theo;
    /// chỉnh điểm trắng rồi khôi phục (đọc ngược DDC); gán Display P3. Trả mọi thứ như cũ.
    static func colorTest() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        let app = Shared.app
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + name)
            if !ok { failures += 1 }
        }
        guard let ext0 = app.displays.first(where: { !$0.isBuiltIn }) else { print("cần màn ngoài"); exit(2) }
        let ext = { app.displays.first { $0.id == ext0.id } }
        let hdrBefore = ext0.hdrOn
        let pop = { c.panelContentView }
        let win = { MainWindowController.shared.windowContentView }
        func edr() -> Double {
            Double(NSScreen.screens.first { $0.displayID == ext0.id }?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 0)
        }
        func readDDC(_ code: UInt8, _ done: @escaping (Int?) -> Void) {
            Task { @MainActor in done(await app.brightnessService.readVCP(code, on: ext0).map { Int($0.current) }) }
        }
        var wbBefore: WhiteBalance?
        // Giá trị gốc đã lưu (của người dùng) — test không được làm mất nó.
        let originalKey = "whiteBalance." + ext0.identity.key
        let savedOriginal = UserDefaults.standard.data(forKey: originalKey)

        let steps: [(Double, () -> Void)] = [
            (1.0, { check("\(ext0.name) hỗ trợ HDR", ext0.hasHDR)
                    if hdrBefore { app.setHDR(ext0, on: false) }
                    MainWindowController.shared.show()
                    MainWindowController.shared.nav.selection = .display(ext0.id)
                    c.openOnExternalForTesting() }),
            (4.0, { axClick("HDR \(ext0.name)", in: pop()) }),
            (8.0, { check("bật HDR từ popover", ext()?.hdrOn == true)
                    check(String(format: "màn nhận HDR: khoảng HDR %.0f×", edr()), edr() > 1)
                    check("cửa sổ hiện HDR bật theo (\(axValue("HDR \(ext0.name)", in: win()) ?? "nil"))",
                          ["1", "on"].contains(axValue("HDR \(ext0.name)", in: win()) ?? ""))
                    axPress("HDR \(ext0.name)", in: win()) }),
            (12.0, { check("tắt HDR từ cửa sổ", ext()?.hdrOn == false)
                     // NSScreen giữ khoảng HDR cũ trong cùng tiến trình sau khi tắt; đọc thẳng từ MonitorPanel.
                     check("màn về SDR (MonitorPanel: HDR \(MonitorPanel.info()[ext0.id]?.hdrOn == true ? "bật" : "tắt"))",
                           MonitorPanel.info()[ext0.id]?.hdrOn == false)
                     wbBefore = app.whiteBalance[ext0.id]
                     check("đọc điểm trắng qua DDC: \(wbBefore.map { "\($0.red)/\($0.green)/\($0.blue)" } ?? "nil")", wbBefore != nil)
                     if var w = wbBefore { w.red += 1; app.setWhiteBalance(w, for: ext0) } }),
            (13.5, { readDDC(0x16) { r in
                         check("chỉnh Đỏ +1 → màn thật = \(r ?? -1)", r == (wbBefore?.red ?? -9) + 1)
                         check("có giá trị gốc để khôi phục", app.originalWhiteBalance(ext0) != nil)
                         // Trả đúng số lúc bắt đầu (không gọi Khôi phục: nó về giá trị gốc của người dùng)
                         if let w = wbBefore { app.setWhiteBalance(w, for: ext0) }
                     } }),
            (15.0, { readDDC(0x16) { r in
                         check("trả về như lúc đầu → màn thật = \(r ?? -1)", r == wbBefore?.red)
                         // Giữ nguyên bản ghi giá trị gốc của người dùng như trước khi test
                         if let savedOriginal { UserDefaults.standard.set(savedOriginal, forKey: originalKey) }
                         else { UserDefaults.standard.removeObject(forKey: originalKey) }
                     }
                     app.useDisplayP3(ext0) }),
            (17.0, { check("hồ sơ màu = \(ColorService.profileName(ext0.id) ?? "nil")", ColorService.usesDisplayP3(ext0.id))
                     check("không có lỗi", app.errorMessage == nil)
                     if let e = ext(), e.hdrOn != hdrBefore { app.setHDR(e, on: hdrBefore) }
                     MainWindowController.shared.close() }),
            (19.0, { print(failures == 0 ? "TẤT CẢ ĐẠT" : "\(failures) lỗi")
                     exit(failures == 0 ? 0 : 1) }),
        ]
        for (t, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { step() } }
        }
    }
}

extension DevTools {
    /// Bộ nhớ thật của tiến trình (phys_footprint, MB) — số mà Activity Monitor gọi là "Memory".
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    /// Đo tài nguyên: mở/đóng popover 15 lần, mở cửa sổ + chuyển trang + đóng 5 lần, rồi ngồi yên
    /// `PROFILE_IDLE` giây (mặc định 40) để đo `leaks`/CPU từ ngoài. In bộ nhớ sau mỗi giai đoạn.
    static func profile() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        let app = Shared.app
        let idle = ProcessInfo.processInfo.environment["PROFILE_IDLE"].flatMap(Double.init) ?? 40
        var t = 1.0
        func at(_ dt: Double, _ f: @escaping () -> Void) {
            t += dt
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } }
        }
        at(0) { print(String(format: "bắt đầu: %.1f MB", footprintMB())) }
        for i in 0..<15 {
            at(0.35) { c.openOnExternalForTesting(); c.layout.toolsOpen = i % 2 == 0; c.layout.openTool = i % 3 == 0 ? "arrange" : nil }
            at(0.35) { c.close() }
        }
        at(0.5) { print(String(format: "sau 15 lần mở/đóng popover: %.1f MB", footprintMB())) }
        let windowCycles = ProcessInfo.processInfo.environment["PROFILE_WINDOWS"].flatMap(Int.init) ?? 5
        for k in 0..<windowCycles {
            if k == 5 || k == 10 {
                at(0.6) { print(String(format: "sau \(k) lần mở/đóng cửa sổ: %.1f MB · cửa sổ còn tồn tại: \(NSApp.windows.count)", footprintMB())) }
            }
            at(0.4) { MainWindowController.shared.show(); MainWindowController.shared.nav.selection = app.displays.first.map { .display($0.id) } }
            at(0.6) { MainWindowController.shared.nav.selection = app.displays.last.map { .display($0.id) } }
            at(0.6) { MainWindowController.shared.nav.selection = .tools }
            at(0.6) { MainWindowController.shared.nav.selection = .general }
            at(0.4) { MainWindowController.shared.close() }
        }
        at(1.5) {
            print(String(format: "sau \(windowCycles) lần mở/đóng cửa sổ: %.1f MB · cửa sổ còn tồn tại: \(NSApp.windows.count)", footprintMB()))
            print("PROFILE_READY pid=\(ProcessInfo.processInfo.processIdentifier)")
            fflush(stdout)
        }
        at(idle) {
            print(String(format: "cuối (đã ngồi yên %.0f s): %.1f MB", idle, footprintMB()))
            exit(0)
        }
    }
}

extension DevTools {
    /// Popover có neo đúng dưới icon trên màn `display` không, đo bằng toạ độ WindowServer đang vẽ
    /// (CGWindowList + CGDisplayBounds, gốc trên-trái) — không qua NSScreen, vì AppKit có lúc báo đổi màn
    /// trễ vài giây. Đúng: tấm kính giữ khoảng cách tới mép phải màn như lúc mở (icon xếp từ mép phải)
    /// và mép trên ngay dưới menu bar.
    static func popoverAnchoredCheck(display: CGDirectDisplayID, fromRight: CGFloat) -> (ok: Bool, detail: String) {
        guard let c = AppDelegate.statusItem else { return (false, "không có icon") }
        guard let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(c.panelWindowNumber)) as? [[String: Any]])?.first,
              let dict = info[kCGWindowBounds as String] as? NSDictionary,
              let win = CGRect(dictionaryRepresentation: dict) else { return (false, "không đọc được cửa sổ") }
        let i = StatusItemController.shadowInset
        let glassMidX = win.minX + win.width / 2
        let glassTop = win.minY + i
        let screen = CGDisplayBounds(display)
        let dx = screen.maxX - glassMidX, below = glassTop - screen.minY
        // Icon thật nằm trên màn này (màn chính) thì so với chính nó: mỗi menu bar xếp icon thưa/dày khác nhau
        // (màn có tai thỏ xếp dày hơn), nên khoảng cách tới mép phải đo ở màn khác lệch vài điểm (đo: 536 / 544).
        // Toạ độ x của AppKit và CoreGraphics trùng nhau.
        var want = fromRight
        if let icon = c.activeIcon, icon.displayID == display { want = screen.maxX - icon.frame.midX }
        let ok = c.isShown && screen.contains(CGPoint(x: glassMidX, y: glassTop + 1))
            && abs(dx - want) < 1.5 && below > 20 && below < 50
        return (ok, "cách mép phải \(Int(dx)) (cần \(Int(want))), dưới mép trên \(Int(below))")
    }

    static func popoverFromRight(display: CGDirectDisplayID) -> CGFloat? {
        guard let c = AppDelegate.statusItem,
              let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(c.panelWindowNumber)) as? [[String: Any]])?.first,
              let dict = info[kCGWindowBounds as String] as? NSDictionary,
              let win = CGRect(dictionaryRepresentation: dict) else { return nil }
        return CGDisplayBounds(display).maxX - win.midX
    }

    /// Chẩn đoán: popover đang mở, đổi màn chính sang màn ngoài rồi đổi lại; mỗi 0,1 s in vị trí tấm kính
    /// (chỉ khi đổi) và kiểm tra nó còn neo dưới icon trên màn đã mở. `builtIn`: mở trên màn tích hợp.
    static func mainTrace(builtIn: Bool) {
        let app = Shared.app
        guard let c = AppDelegate.statusItem,
              let ext = app.displays.first(where: { !$0.isBuiltIn }),
              let mac = app.displays.first(where: \.isBuiltIn) else { print("cần 2 màn"); exit(2) }
        let home = builtIn ? mac.id : ext.id
        let start = Date()
        var last = "", bad = 0, fromRight: CGFloat?
        var phase = "mở"
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated {
            guard let r = fromRight else { return }
            let (ok, detail) = popoverAnchoredCheck(display: home, fromRight: r)
            let line = "\(phase): \(detail) · \(ok ? "OK" : "LỆCH")"
            if line != last { print(String(format: "%5.1f ", Date().timeIntervalSince(start)) + line); fflush(stdout); last = line }
            if !ok && phase.hasSuffix("ổn") { bad += 1 }
        } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            print(String(format: "%5.1f   ---- didChangeScreenParameters", Date().timeIntervalSince(start))); fflush(stdout)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { c.openOnExternalForTesting(builtIn: builtIn) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            fromRight = popoverFromRight(display: home)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { phase = "→ngoài"; app.makeMain(ext) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.5) { phase = "→ngoài ổn" }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.5) { phase = "→tích hợp"; app.makeMain(mac) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.5) { phase = "→tích hợp ổn" }
        DispatchQueue.main.asyncAfter(deadline: .now() + 14.5) {
            if let m = app.displays.first(where: \.isBuiltIn), !m.isMain { app.makeMain(m) }
            print(bad == 0 ? "KẾT QUẢ: neo đúng" : "KẾT QUẢ: lệch \(bad) mẫu sau khi đã ổn định")
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { exit(bad == 0 ? 0 : 1) }
        }
    }
}

extension DevTools {
    /// Bấm thật công cụ "Tắt màn tích hợp": tắt → không đếm ngược, 20 giây sau vẫn tắt (lỗi cũ: tự bật lại
    /// sau 15 giây khi popover đóng) → bật lại bằng icon phát sáng; tắt/bật từ cửa sổ; giả lập ngủ dậy.
    /// Cuối cùng màn tích hợp phải sáng và màn chính như cũ.
    static func builtInOffTest() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        let app = Shared.app
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + name)
            if !ok { failures += 1 }
        }
        guard let mac = app.displays.first(where: \.isBuiltIn), app.displays.contains(where: { !$0.isBuiltIn }) else {
            print("cần màn tích hợp + màn ngoài"); exit(2)
        }
        let mainBefore = CGMainDisplayID()
        let pop = { c.panelContentView }
        let win = { MainWindowController.shared.windowContentView }
        func macOn() -> Bool { CGDisplayIsOnline(mac.id) != 0 && app.displays.contains { $0.id == mac.id } }
        func openTools(on display: CGDirectDisplayID? = nil) {
            if let display { c.open(on: display) } else { c.openOnExternalForTesting() }
            c.layout.toolsOpen = true; c.layout.openTool = nil
        }

        let steps: [(Double, () -> Void)] = [
            (1.0, { openTools(on: mac.id) }),     // như người dùng: bấm icon trên menu bar màn tích hợp
            (2.0, { check("popover có công cụ Tắt màn tích hợp", axFind("Tắt màn tích hợp", in: pop()) != nil)
                    axClick("Tắt màn tích hợp", in: pop()) }),
            (4.0, { check("bấm → màn tích hợp tắt hẳn", !macOn() && app.builtInDisabled != nil)
                    check("không bắt xác nhận / đếm ngược", app.pending == nil)
                    c.close() }),                  // bấm ra ngoài: popover đóng
            (24.0, { check("20 giây sau vẫn tắt (không tự bật lại)", !macOn() && app.builtInDisabled != nil)
                     openTools() }),
            (25.0, { check("icon phát sáng “Bật lại màn tích hợp” ở tiêu đề Công cụ",
                           axFind("Bật lại màn tích hợp", in: pop()) != nil)
                     axClick("Bật lại màn tích hợp", in: pop()) }),
            (27.5, { check("icon phát sáng → màn tích hợp sáng lại", macOn() && app.builtInDisabled == nil)
                     MainWindowController.shared.show()
                     MainWindowController.shared.nav.selection = .tools }),
            (29.0, { axPress("Tắt màn tích hợp (cửa sổ)", in: win()) }),
            (31.0, { check("tắt từ cửa sổ", !macOn())
                     axPress("Tắt màn tích hợp (cửa sổ)", in: win()) }),
            (33.5, { check("bật lại từ cửa sổ", macOn() && app.builtInDisabled == nil)
                     MainWindowController.shared.close()
                     app.setBuiltInEnabled(false) }),
            // Giả lập ngủ dậy: macOS bật lại màn tích hợp từ ngoài Lumina.
            (35.5, { NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
                     try? DisplayPowerService.setEnabled(mac.id, true) }),
            (39.5, { check("ngủ dậy, macOS bật lại màn → Lumina tắt lại", !macOn() && app.builtInDisabled != nil)
                     app.setBuiltInEnabled(true) }),
            (42.0, { check("người dùng bật lại ngay sau khi ngủ dậy → vẫn sáng", macOn() && app.builtInDisabled == nil)
                     check("màn chính trở lại như trước", CGMainDisplayID() == mainBefore)
                     if app.builtInDisabled != nil { app.setBuiltInEnabled(true) } }),
            (43.0, { print(failures == 0 ? "TẤT CẢ ĐẠT" : "\(failures) lỗi")
                     exit(failures == 0 ? 0 : 1) }),
        ]
        for (t, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { step() } }
        }
    }
}


extension DevTools {
    /// Icon menu bar là công tắc: bấm mở, bấm nữa đóng. Giả lập đúng thứ tự hệ thống gửi khi popover đang mở:
    /// nhấn chuột (popover tự đóng vì "bấm ra ngoài") rồi nhả chuột (nút icon chạy).
    static func iconToggleTest() {
        guard let c = AppDelegate.statusItem else { exit(2) }
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + name)
            if !ok { failures += 1 }
        }
        let steps: [(Double, () -> Void)] = [
            (1.0, { c.clickIconForTesting() }),
            (1.5, { check("bấm icon → mở", c.isShown); c.clickIconForTesting() }),
            (2.0, { check("bấm lần nữa → đóng, không nháy mở lại", !c.isShown); c.clickIconForTesting() }),
            (2.5, { check("bấm tiếp → mở", c.isShown); c.clickIconForTesting() }),
            (3.0, { check("bấm tiếp → đóng", !c.isShown)
                    print(failures == 0 ? "TẤT CẢ ĐẠT" : "\(failures) lỗi")
                    exit(failures == 0 ? 0 : 1) }),
        ]
        for (t, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { step() } }
        }
    }
}
