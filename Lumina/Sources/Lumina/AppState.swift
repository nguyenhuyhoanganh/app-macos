import AppKit
import CoreGraphics
import LuminaCore
import Observation

/// Thay đổi đang chờ người dùng xác nhận (độ phân giải hoặc góc xoay); tự hoàn tác khi hết giờ.
struct PendingChange {
    enum Revert: Equatable {
        case mode(Int32)
        case rotation(Int)
    }

    let displayID: CGDirectDisplayID
    let summary: String
    let revert: Revert
    let timer: AutoRevert
    /// Bố cục các màn trước thay đổi: hoàn tác thì trả cả vị trí (macOS không tự dời màn về chỗ cũ).
    let arrangement: [CGDirectDisplayID: CGRect]
}

@MainActor @Observable
final class AppState {
    let registry = DisplayRegistry()
    @ObservationIgnored let brightnessService = BrightnessService()
    @ObservationIgnored private let sleepGuard = SleepGuard()
    @ObservationIgnored private lazy var modeService = ModeService(registry: registry)
    @ObservationIgnored let keyService = BrightnessKeyService()
    @ObservationIgnored let osd = BrightnessOSD()

    private(set) var brightness: [CGDirectDisplayID: BrightnessState] = [:]
    private(set) var pending: PendingChange?
    private(set) var now = Date()
    var errorMessage: String?

    /// Công cụ: ngăn màn hình ngủ. Nhớ qua các lần mở app.
    var preventSleep: Bool = UserDefaults.standard.bool(forKey: "preventSleep") {
        didSet {
            guard preventSleep != oldValue else { return }
            if !sleepGuard.set(preventSleep) {
                errorMessage = "Không bật được chế độ ngăn ngủ."
                preventSleep = false
            }
            UserDefaults.standard.set(preventSleep, forKey: "preventSleep")
        }
    }

    /// Màn Lumina đã tắt hẳn (công cụ "Tắt màn tích hợp"). Màn tắt biến khỏi danh sách của macOS,
    /// nên nhớ lại (cả qua lần mở app sau, nếu app thoát bất thường) để luôn còn nút bật lại.
    private(set) var disabledDisplays: [DisabledDisplay] = AppState.loadDisabled() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(disabledDisplays), forKey: "disabledDisplays") }
    }

    /// Mở cùng máy. Giữ ở đây (không phải trong view) để popover và cửa sổ luôn hiện cùng một giá trị.
    private(set) var launchAtLogin = LoginItem.isEnabled

    /// Gọi đăng ký/huỷ rồi giữ giá trị người dùng chọn. Không đọc lại trạng thái ngay:
    /// SMAppService cập nhật hơi trễ, đọc lại ngay sẽ thấy "chưa bật" và làm công tắc nhảy ngược (lỗi đã gặp).
    func setLaunchAtLogin(_ on: Bool) {
        do {
            try LoginItem.set(on)
            launchAtLogin = on
        } catch {
            errorMessage = "Không đổi được “Mở cùng máy”: \(error.localizedDescription)"
            launchAtLogin = LoginItem.isEnabled
        }
    }

    func refreshLoginItem() { launchAtLogin = LoginItem.isEnabled }

    @ObservationIgnored private var ticker: Timer?
    /// Sau khi hoàn tác: bố cục cần trả lại khi các màn đã về đúng kích thước cũ (hết hạn thì thôi).
    @ObservationIgnored private var arrangementToRestore: (layout: [CGDirectDisplayID: CGRect], until: Date)?
    /// Lúc máy/màn vừa ngủ dậy: trong một lúc sau đó, màn đã tắt mà sáng lại là do macOS, không phải người dùng.
    @ObservationIgnored private var wokeAt: Date?

    init() {
        if preventSleep { sleepGuard.set(true) }
        keyService.onPress = { [weak self] up, fine, point in
            self?.handleBrightnessKey(up: up, fine: fine, at: point) ?? false
        }
        keyService.onStatusChange = { [weak self] in self?.keysActive = self?.keyService.isActive ?? false }
        keyService.setEnabled(brightnessKeys)
        // Đợi tap kịp tạo (nếu đã có quyền) rồi mới quyết định có cần hỏi không.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.promptForKeyPermissionIfNeeded() }
        nitsProfiles = Self.loadProfiles()
        defer { updateSyncTimer() }
        registry.onChange = { [weak self] in self?.displaysChanged() }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.wokeAt = Date()
                    self?.registry.scheduleReload()
                    self?.brightnessService.reapplyGamma()   // ngủ dậy macOS trả bảng gamma về gốc
                }
            }
        }
        displaysChanged()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.brightnessService.restoreGamma()
                self?.reenableAllDisplays()   // thoát Lumina thì không để màn nào tắt mà không còn nút bật lại
            }
        }
    }

    var displays: [DisplaySnapshot] { registry.displays }

    // MARK: Nhận diện màn

    private func displaysChanged() {
        migrateLegacyKeys()
        brightnessService.rescan(registry.displays)
        updateBoosts()
        brightnessService.reapplyGamma()   // đổi cấu hình màn làm macOS trả bảng gamma về gốc
        let ids = Set(registry.displays.map(\.id))
        brightness = brightness.filter { ids.contains($0.key) }
        // Màn rút ra: lần cắm lại khôi phục mức gamma đã lưu như lúc mở app.
        let keys = Set(registry.displays.map(\.identity.key))
        restoredGamma = restoredGamma.filter { keys.contains($0) }
        if let p = pending, !ids.contains(p.displayID) { finishPending() } // màn bị rút: bỏ hoàn tác
        checkDisabledDisplays()
        restoreArrangementIfNeeded()
        refreshBrightness()
    }

    private var currentArrangement: [CGDirectDisplayID: CGRect] {
        Dictionary(uniqueKeysWithValues: registry.displays.map { ($0.id, $0.bounds) })
    }

    /// Hoàn tác đổi độ phân giải/xoay xong (màn về kích thước cũ) mà macOS đã dời màn: đặt lại vị trí cũ.
    private func restoreArrangementIfNeeded() {
        guard let r = arrangementToRestore else { return }
        guard Date() < r.until else { arrangementToRestore = nil; return }
        let current = currentArrangement
        guard Set(current.keys) == Set(r.layout.keys),
              r.layout.allSatisfy({ current[$0.key]?.size == $0.value.size }) else { return }   // chưa đổi xong: đợi lần sau
        arrangementToRestore = nil
        guard let origins = ArrangementPlanner.restoreOrigins(saved: r.layout, current: current) else { return }
        willReconfigure()   // popover đang mở không coi việc dựng lại màn là bấm ra ngoài
        do { try ArrangementService().setOrigins(origins) }
        catch { errorMessage = "Không trả được vị trí màn: \(error.localizedDescription)" }
        registry.scheduleReload()
    }

    // MARK: Độ sáng

    func refreshBrightness() {
        for d in registry.displays {
            Task { [weak self] in
                guard let self else { return }
                let state = await self.brightnessService.read(d)
                self.brightness[d.id] = state
                self.restoreSavedGamma(d, state)
                // Đồng bộ sau khi đọc xong BẤT KỲ màn nào: màn tích hợp đọc rất nhanh, DDC của màn ngoài
                // về sau. Nếu chỉ đồng bộ khi đọc xong màn chuẩn thì lúc đó chưa có độ sáng màn ngoài,
                // và màn ngoài cứ đứng nguyên mức cũ tới khi màn chuẩn đổi (lỗi đã gặp sau khi khởi động).
                if self.brightnessSync { self.syncBrightness() }
            }
        }
    }

    /// Đặt vị trí thanh độ sáng gộp (như BetterDisplay): đoạn dưới làm tối phần mềm, đoạn giữa chỉnh phần cứng,
    /// đoạn trên 100% (nếu bật) tăng sáng bằng EDR.
    func setBrightness(_ value: Double, for d: DisplaySnapshot) {
        guard let state = brightness[d.id] else { return }
        apply(value, to: d, kind: state.kind)
        guard brightnessSync, let source = syncSource else { return }
        if d.id == source.id {
            syncBrightness()
        } else if let sv = brightness[source.id]?.value, BrightnessSync.isCalibrationDrag(value) {
            // Kéo màn phụ trong lúc đồng bộ = chỉnh cho khớp mắt: nhớ thành mức bù của màn đó.
            let sm = model(for: source), tm = model(for: d)
            updateProfile(d, resync: false) {
                $0.ratio = BrightnessSync.ratio(sourceValue: sv, source: sm, targetValue: value, target: tm)
            }
        }
    }

    /// macOS đổi độ sáng màn Apple ngoài Lumina (Control Center, tự chỉnh theo ánh sáng phòng, phím độ sáng
    /// khi Lumina không giữ phím). macOS không biết lớp làm tối phần mềm, nên khi đó bỏ lớp này và theo phần cứng.
    @discardableResult
    func reconcileSystemBrightness(_ d: DisplaySnapshot) -> Bool {
        guard let state = brightness[d.id], state.kind == .system,
              let hw = brightnessService.systemBrightness(d.id), abs(hw - state.hardware) > 0.003 else { return false }
        if state.isDimmedInSoftware || state.isBoosted {
            brightnessService.clearGammaAdjustment(d.id)
            saveGamma(1, for: d)
        }
        brightness[d.id] = BrightnessState(kind: .system, boost: state.boost, hardware: hw, software: 1)
        return true
    }

    /// Áp một vị trí thanh, ghi trạng thái và nhớ mức gamma (làm tối / tăng sáng) cho lần mở app sau.
    @discardableResult
    private func apply(_ value: Double, to d: DisplaySnapshot, kind: BrightnessKind) -> BrightnessState {
        let state = brightnessService.set(value, for: d, kind: kind)
        brightness[d.id] = state
        saveGamma(state.gammaLevel, for: d)
        return state
    }

    // MARK: Nhớ làm tối / tăng sáng qua lần mở app

    /// Mức bảng gamma theo khoá màn (ổn định qua khởi động lại): < 1 làm tối, > 1 tăng sáng.
    @ObservationIgnored private var savedGamma: [String: Double] =
        (UserDefaults.standard.dictionary(forKey: "gammaLevels") as? [String: Double]) ?? [:]
    @ObservationIgnored private var restoredGamma: Set<String> = []

    private func saveGamma(_ level: Double, for d: DisplaySnapshot) {
        let key = d.identity.key
        let new: Double? = abs(level - 1) > 0.0005 ? level : nil
        guard savedGamma[key] != new else { return }
        savedGamma[key] = new
        UserDefaults.standard.set(savedGamma, forKey: "gammaLevels")
    }

    /// Lần đọc đầu tiên của mỗi màn (mở app, cắm lại): áp lại mức đã lưu nếu phần cứng vẫn đứng đúng chỗ.
    private func restoreSavedGamma(_ d: DisplaySnapshot, _ state: BrightnessState) {
        let key = d.identity.key
        guard !restoredGamma.contains(key) else { return }
        restoredGamma.insert(key)
        guard let saved = savedGamma[key] else { return }
        guard let level = SavedBrightness.restore(saved: saved, hardware: state.hardware, scale: state.kind.scale,
                                                  boostAvailable: state.boost != nil) else {
            saveGamma(1, for: d)   // phần cứng đã đổi trong lúc Lumina tắt: bỏ mức cũ
            return
        }
        let target = BrightnessState(kind: state.kind, boost: state.boost, hardware: state.hardware,
                                     software: min(level, 1), factor: max(level, 1))
        apply(target.value, to: d, kind: state.kind)
        if brightnessSync { syncBrightness() }
    }

    /// Cho bài kiểm thử: như vừa mở lại app (bảng gamma về gốc, đọc lại và khôi phục mức đã lưu).
    func simulateRelaunchForTesting() {
        brightnessService.restoreGamma()
        restoredGamma = []
        brightness = [:]
        refreshBrightness()
    }

    // MARK: Tăng sáng vượt 100% (XDR/HDR)

    /// Bật tăng sáng cho từng màn (theo khoá màn), mặc định tắt như BetterDisplay.
    @ObservationIgnored private var boostOn: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "brightnessBoost") ?? [])
    private(set) var boostRevision = 0

    func isBoostOn(_ d: DisplaySnapshot) -> Bool { boostOn.contains(d.identity.key) }

    /// Hệ số tăng sáng tối đa nếu màn làm được (đang có khoảng EDR), nil nếu không.
    /// Màn tích hợp XDR: tới `user-accessible-max-nits` của macOS (1000 nit) so với mức SDR tối đa của hồ sơ nit;
    /// màn HDR ngoài (đang bật HDR): tới khoảng EDR, tối đa 2×.
    func boostCapability(_ d: DisplaySnapshot) -> Double? {
        guard let screen = NSScreen.screens.first(where: { $0.displayID == d.id }) else { return nil }
        let headroom = Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
        guard headroom > 1.05 else { return nil }
        let cap = d.isBuiltIn ? PrivateAPI.builtInMaxNits.map { $0.extended / $0.sdr } ?? 1000 / profile(for: d).maxNits : 2
        let factor = min(headroom, cap)
        return factor > 1.05 ? factor : nil
    }

    func setBoost(_ on: Bool, for d: DisplaySnapshot) {
        if on { boostOn.insert(d.identity.key) } else { boostOn.remove(d.identity.key) }
        UserDefaults.standard.set(Array(boostOn).sorted(), forKey: "brightnessBoost")
        let wasBoosted = brightness[d.id]?.isBoosted ?? false
        updateBoosts()
        guard let state = brightness[d.id] else { return }
        if wasBoosted && !on {
            apply(1, to: d, kind: state.kind)   // tắt tăng sáng khi đang tăng: về 100%
        } else {
            // Cùng độ sáng, chỉ đổi thang: vị trí thanh tính lại theo thang mới.
            brightness[d.id] = BrightnessState(kind: state.kind, boost: brightnessService.boost[d.id],
                                               hardware: state.hardware, software: state.software, factor: state.factor)
        }
        boostRevision += 1
    }

    /// Cấu hình tăng sáng của mọi màn cho BrightnessService (theo cài đặt + khả năng EDR hiện tại).
    private func updateBoosts() {
        var boosts: [CGDirectDisplayID: BrightnessBoost] = [:]
        for d in registry.displays where isBoostOn(d) {
            if let factor = boostCapability(d) {
                boosts[d.id] = BrightnessBoost(maxFactor: factor, scale: brightnessService.kind(for: d).scale)
            }
        }
        brightnessService.boost = boosts
    }

    // MARK: Phím độ sáng (F1/F2) theo màn dưới con trỏ

    /// Phím độ sáng chỉnh màn đang có con trỏ chuột (như BetterDisplay “Screen with the mouse pointer”).
    var brightnessKeys: Bool = UserDefaults.standard.object(forKey: "brightnessKeys") as? Bool ?? true {
        didSet {
            guard brightnessKeys != oldValue else { return }
            UserDefaults.standard.set(brightnessKeys, forKey: "brightnessKeys")
            keyService.setEnabled(brightnessKeys)
        }
    }

    /// Lumina đang giữ phím độ sáng (đã có quyền Trợ năng và tạo được event tap).
    private(set) var keysActive = false

    /// Một lần nhấn (hoặc giữ lặp) phím độ sáng. Trả về false để macOS xử lý như thường.
    func handleBrightnessKey(up: Bool, fine: Bool, at point: CGPoint) -> Bool {
        let frames = registry.displays.map { (id: $0.id, frame: $0.bounds) }
        guard let id = PointerDisplay.display(at: point, in: frames),
              let pointed = registry.displays.first(where: { $0.id == id }) else { return false }
        // Đang đồng bộ: phím chỉnh màn chuẩn để mọi màn cùng đi (chỉnh màn phụ sẽ thành mức bù).
        let target = brightnessSync && pointed.id != syncSource?.id && brightness[pointed.id] != nil ? (syncSource ?? pointed) : pointed
        reconcileSystemBrightness(target)
        guard let state = brightness[target.id] else { return false }   // chưa đọc xong độ sáng: để macOS lo
        // Bật tăng sáng: mốc 100% không trùng ô nào, nên thêm một nấc dừng ở đó.
        let stops = state.boost.map { [$0.neutralPosition] } ?? []
        setBrightness(BrightnessStep.next(state.value, up: up, fine: fine, stops: stops), for: target)
        if let shown = brightness[pointed.id] {
            osd.show(value: shown.value, percent: shown.percent(), symbol: pointed.isBuiltIn ? "sun.max.fill" : "display",
                     dimmed: shown.isDimmedInSoftware, boosted: shown.isBoosted)
        }
        return true
    }

    func openAccessibilitySettings() { keyService.requestPermission() }

    /// Mở Lumina mà phím độ sáng chưa có quyền (lần đầu, hoặc sau khi cập nhật — app ký ad-hoc nên macOS coi
    /// bản mới là app khác): hỏi một lần cho mỗi bản cài, nút "Cấp quyền" đưa thẳng tới trang xin quyền.
    /// Chỉ với bản trong /Applications: bản chạy kiểm thử không bật hộp thoại chặn luồng chính.
    private func promptForKeyPermissionIfNeeded() {
        guard brightnessKeys, !keysActive, Bundle.main.bundlePath.hasPrefix("/Applications/"),
              let exe = Bundle.main.executableURL,
              let built = (try? exe.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return }
        let build = String(Int(built.timeIntervalSince1970))
        guard UserDefaults.standard.string(forKey: "keyPermissionPromptBuild") != build else { return }
        UserDefaults.standard.set(build, forKey: "keyPermissionPromptBuild")
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Cho phép Lumina dùng phím độ sáng"
        alert.informativeText = "Để F1/F2 chỉnh đúng màn đang có con trỏ chuột, macOS cần bạn cho phép Lumina.\n\n"
            + "Bấm “Cấp quyền”: Lumina mở đúng trang Cài đặt. Ở đó bấm + › Lumina.app › “Override System Protections”, "
            + "bấm OK từng mục rồi xác nhận bằng vân tay hoặc mật khẩu. macOS không cho app nào tự cấp quyền này, "
            + "nên bước xác nhận luôn là của bạn."
        alert.addButton(withTitle: "Cấp quyền")
        alert.addButton(withTitle: "Để sau")
        if alert.runModal() == .alertFirstButtonReturn { keyService.requestPermission() }
    }

    // MARK: Đồng bộ độ sáng (theo nit)

    /// Các màn khác bám theo số nit (ước lượng) của màn chuẩn — màn tích hợp nếu có.
    var brightnessSync: Bool = UserDefaults.standard.bool(forKey: "brightnessSync") {
        didSet {
            guard brightnessSync != oldValue else { return }
            UserDefaults.standard.set(brightnessSync, forKey: "brightnessSync")
            updateSyncTimer()
            if brightnessSync { syncBrightness() }
        }
    }

    /// Hồ sơ nit người dùng đã chỉnh, theo `DisplayIdentity.key` (nhớ qua các lần cắm/rút).
    private(set) var nitsProfiles: [String: NitsProfile] = [:]
    @ObservationIgnored private var syncTimer: Timer?

    var syncSource: DisplaySnapshot? {
        registry.displays.first(where: \.isBuiltIn) ?? registry.displays.first(where: \.isMain)
    }

    var canSyncBrightness: Bool {
        registry.displays.count >= 2 && registry.displays.allSatisfy { brightness[$0.id] != nil }
    }

    func profile(for d: DisplaySnapshot) -> NitsProfile {
        if let p = nitsProfiles[d.identity.key] { return p }
        let screen = NSScreen.screens.first { $0.displayID == d.id }
        return NitsProfile.defaults(name: screen?.localizedName ?? d.name, isBuiltIn: d.isBuiltIn,
                                    hardwareControl: brightness[d.id]?.kind != .software,
                                    hdrHeadroom: Double(screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1))
    }

    /// Màn chuẩn đang bật "Tự động điều chỉnh độ sáng": khi phòng sáng, macOS có thể đẩy màn sáng thêm
    /// (tới ~1000 nit) mà thanh độ sáng không đổi — Lumina không thấy phần đó nên màn kia có thể lệch.
    var syncSourceAutoBrightness: Bool {
        guard let source = syncSource else { return false }
        return PrivateAPI.isAutoBrightnessOn(source.id) ?? false
    }

    /// Màn này đang đứng ở giới hạn vì màn chuẩn sáng/tối hơn mức nó làm được.
    func syncLimit(for d: DisplaySnapshot) -> BrightnessSync.Limit {
        guard brightnessSync, let source = syncSource, d.id != source.id,
              let sv = brightness[source.id]?.value else { return .none }
        return BrightnessSync.limit(sourceValue: sv, source: model(for: source), target: model(for: d))
    }

    /// Hồ sơ nit của màn + thang gộp theo cách điều khiển của nó.
    func model(for d: DisplaySnapshot) -> BrightnessModel {
        BrightnessModel(profile: profile(for: d), scale: (brightness[d.id]?.kind ?? .software).scale,
                        boost: brightness[d.id]?.boost)
    }

    /// Số nit ước lượng của màn lúc này.
    func nits(for d: DisplaySnapshot) -> Double? {
        brightness[d.id].map { model(for: d).nits(at: $0.value) }
    }

    func updateProfile(_ d: DisplaySnapshot, resync: Bool = true, _ change: (inout NitsProfile) -> Void) {
        var p = profile(for: d)
        change(&p)
        p.maxNits = max(p.maxNits, p.minNits + 10)
        nitsProfiles[d.identity.key] = p
        Self.saveProfiles(nitsProfiles)
        if resync, brightnessSync { syncBrightness() }
    }

    func resetProfile(_ d: DisplaySnapshot) {
        nitsProfiles[d.identity.key] = nil
        Self.saveProfiles(nitsProfiles)
        if brightnessSync { syncBrightness() }
    }

    /// Đặt mọi màn khác theo số nit của màn chuẩn.
    func syncBrightness() {
        guard brightnessSync, let source = syncSource, let sv = brightness[source.id]?.value else { return }
        let sm = model(for: source)
        for d in registry.displays where d.id != source.id {
            guard let state = brightness[d.id] else { continue }
            let v = BrightnessSync.target(sourceValue: sv, source: sm, target: model(for: d))
            guard abs(v - state.value) > 0.003 else { continue }
            apply(v, to: d, kind: state.kind)
        }
    }

    /// Bám theo cả thay đổi ngoài Lumina (phím độ sáng, tự chỉnh theo ánh sáng phòng): đọc màn
    /// tích hợp 3 lần/giây — DisplayServices đọc rất nhẹ. Màn chuẩn là DDC thì không dò (đọc DDC chậm).
    private func updateSyncTimer() {
        syncTimer?.invalidate()
        syncTimer = nil
        guard brightnessSync else { return }
        syncTimer = Timer.scheduledTimer(withTimeInterval: 0.33, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let source = self.syncSource, self.reconcileSystemBrightness(source) else { return }
                self.syncBrightness()
            }
        }
        syncTimer?.tolerance = 0.05   // cho macOS gộp lần thức với timer khác (tiết kiệm pin), trễ thêm ≤ 50 ms
    }

    /// Cài đặt lưu theo khoá cũ (unit number, đổi sau mỗi lần khởi động) → chuyển sang khoá ổn định.
    /// Chỉ chuyển khi đang cắm đúng MỘT màn cùng hãng + model, để không gán nhầm giữa hai màn giống hệt.
    private func migrateLegacyKeys() {
        let defaults = UserDefaults.standard
        for d in registry.displays where d.identity.serial == 0 && d.identity.uuid != nil {
            let same = registry.displays.filter { $0.identity.vendor == d.identity.vendor && $0.identity.model == d.identity.model }
            guard same.count == 1 else { continue }
            let prefix = d.identity.legacyKeyPrefix, key = d.identity.key
            if nitsProfiles[key] == nil, let old = nitsProfiles.keys.sorted().first(where: { $0.hasPrefix(prefix) }) {
                nitsProfiles[key] = nitsProfiles[old]
            }
            nitsProfiles = nitsProfiles.filter { !$0.key.hasPrefix(prefix) }
            if defaults.data(forKey: "whiteBalance." + key) == nil,
               let old = defaults.dictionaryRepresentation().keys.first(where: { $0.hasPrefix("whiteBalance." + prefix) }) {
                defaults.set(defaults.data(forKey: old), forKey: "whiteBalance." + key)
            }
            for old in defaults.dictionaryRepresentation().keys where old.hasPrefix("whiteBalance." + prefix) {
                defaults.removeObject(forKey: old)
            }
        }
        Self.saveProfiles(nitsProfiles)
    }

    private static func loadProfiles() -> [String: NitsProfile] {
        guard let data = UserDefaults.standard.data(forKey: "nitsProfiles") else { return [:] }
        return (try? JSONDecoder().decode([String: NitsProfile].self, from: data)) ?? [:]
    }

    private static func saveProfiles(_ profiles: [String: NitsProfile]) {
        if let data = try? JSONEncoder().encode(profiles) { UserDefaults.standard.set(data, forKey: "nitsProfiles") }
    }

    // MARK: Độ phân giải

    /// Báo trước khi Lumina tự đổi cấu hình màn: popover không coi việc mất focus ngay sau đó
    /// (do hệ thống dựng lại màn) là người dùng bấm ra ngoài.
    private func willReconfigure() {
        NotificationCenter.default.post(name: .luminaWillReconfigure, object: nil)
    }

    func select(_ resolution: Resolution, on d: DisplaySnapshot) {
        guard resolution != d.current.resolution,
              let mode = ModeCatalog.bestMode(for: resolution, preferredRefresh: d.current.refreshRate, in: d.modes) else { return }
        willReconfigure()
        // Đổi tiếp khi đang chờ xác nhận: vẫn hoàn tác về mode ban đầu.
        var previous = d.current.id
        var arrangement = currentArrangement
        if let p = pending {
            if p.displayID == d.id, case .mode(let id) = p.revert {
                previous = id
                arrangement = p.arrangement
            } else { finishPending() }
        }
        do {
            try modeService.apply(modeID: mode.id, to: d.id)
            pending = PendingChange(displayID: d.id, summary: resolution.label, revert: .mode(previous),
                                    timer: AutoRevert(start: Date()), arrangement: arrangement)
            startTicker()
        } catch {
            errorMessage = error.localizedDescription
        }
        registry.scheduleReload()
    }

    // MARK: Xoay màn hình

    /// Xoay một màn; cũng chờ xác nhận và tự hoàn tác sau 15 giây như đổi độ phân giải
    /// (xoay nhầm thì màn hình khó dùng để bấm "Hoàn tác").
    func rotate(_ d: DisplaySnapshot, to degrees: Int) {
        guard degrees != d.rotation else { return }
        willReconfigure()
        var previous = d.rotation
        var arrangement = currentArrangement
        if let p = pending {
            if p.displayID == d.id, case .rotation(let r) = p.revert {
                previous = r
                arrangement = p.arrangement
            } else { finishPending() }
        }
        do {
            try MonitorPanel.setRotation(d.id, degrees: degrees)
            if degrees == previous {
                finishPending()          // xoay về đúng góc ban đầu: không còn gì để hoàn tác
            } else {
                pending = PendingChange(displayID: d.id, summary: "xoay \(degrees)°", revert: .rotation(previous),
                                        timer: AutoRevert(start: Date()), arrangement: arrangement)
                startTicker()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        registry.scheduleReload()
    }

    /// Đưa mọi màn đang xoay về 0° (icon phát sáng của công cụ Xoay).
    func resetRotation() {
        willReconfigure()
        if let p = pending, case .rotation = p.revert { finishPending() }
        for d in registry.displays where d.rotation != 0 {
            do { try MonitorPanel.setRotation(d.id, degrees: 0) }
            catch { errorMessage = error.localizedDescription }
        }
        registry.scheduleReload()
    }

    // MARK: HDR

    /// Bật/tắt HDR (như công tắc "Dải động cao" trong Cài đặt hệ thống › Màn hình).
    func setHDR(_ d: DisplaySnapshot, on: Bool) {
        guard d.hasHDR, d.hdrOn != on else { return }
        willReconfigure()
        do { try MonitorPanel.setHDR(d.id, on: on) }
        catch { errorMessage = error.localizedDescription }
        registry.scheduleReload()
    }

    // MARK: Màu (màn ngoài)

    /// Điểm trắng (độ lợi R/G/B) đọc qua DDC, theo màn.
    private(set) var whiteBalance: [CGDirectDisplayID: WhiteBalance] = [:]
    /// Tăng mỗi khi đổi hồ sơ màu, để giao diện đọc lại tên hồ sơ.
    private(set) var colorProfileRevision = 0

    func refreshWhiteBalance(_ d: DisplaySnapshot) {
        Task { [weak self] in
            guard let self else { return }
            var values: [Int] = []
            for (_, code) in WhiteBalance.codes {
                guard let reply = await self.brightnessService.readVCP(code, on: d) else { return }
                values.append(Int(reply.current))
            }
            self.whiteBalance[d.id] = WhiteBalance(red: values[0], green: values[1], blue: values[2])
        }
    }

    /// Giá trị gốc trước lần đầu Lumina chỉnh, để "Khôi phục" (nhớ qua các lần mở app).
    func originalWhiteBalance(_ d: DisplaySnapshot) -> WhiteBalance? {
        guard let data = UserDefaults.standard.data(forKey: "whiteBalance." + d.identity.key) else { return nil }
        return try? JSONDecoder().decode(WhiteBalance.self, from: data)
    }

    func setWhiteBalance(_ wb: WhiteBalance, for d: DisplaySnapshot) {
        guard let current = whiteBalance[d.id] else { return }
        if originalWhiteBalance(d) == nil, let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: "whiteBalance." + d.identity.key)
        }
        whiteBalance[d.id] = wb
        for (path, code) in WhiteBalance.codes where wb[keyPath: path] != current[keyPath: path] {
            brightnessService.writeVCP(code, value: UInt16(min(max(wb[keyPath: path], 0), 100)), on: d)
        }
    }

    func restoreWhiteBalance(_ d: DisplaySnapshot) {
        guard let original = originalWhiteBalance(d) else { return }
        setWhiteBalance(original, for: d)
        UserDefaults.standard.removeObject(forKey: "whiteBalance." + d.identity.key)
    }

    func useDisplayP3(_ d: DisplaySnapshot) {
        do { try ColorService.useDisplayP3(d.id) }
        catch { errorMessage = error.localizedDescription }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.colorProfileRevision += 1 }
    }

    // MARK: Màn chính, phản chiếu

    func makeMain(_ d: DisplaySnapshot) {
        guard !d.isMain else { return }
        willReconfigure()
        do { try ArrangementService().makeMain(d.id, in: registry.displays) }
        catch { errorMessage = "Không đổi được màn chính: \(error.localizedDescription)" }
        registry.scheduleReload()
    }

    /// Đang phản chiếu: có màn đang mirror màn khác.
    var isMirroring: Bool { !registry.mirroring.isEmpty }
    /// Có ít nhất hai màn đang cắm (kể cả màn đang phản chiếu) thì mới bật phản chiếu được.
    var canMirror: Bool { registry.displays.count + registry.mirroring.count >= 2 }

    func setMirroring(_ on: Bool) {
        guard on != isMirroring, let main = registry.displays.first(where: \.isMain) ?? registry.displays.first else { return }
        willReconfigure()
        if pending != nil { revertPending() }     // đang chờ xác nhận đổi mode/xoay: hoàn tác trước
        do { try MirrorService.set(on, master: main.id) }
        catch { errorMessage = "Không \(on ? "bật" : "tắt") được phản chiếu: \(error.localizedDescription)" }
        registry.scheduleReload()
    }

    // MARK: Sắp xếp màn hình

    func moveDisplay(_ id: CGDirectDisplayID, to proposed: CGPoint) {
        willReconfigure()
        do { try ArrangementService().move(id, to: proposed, in: registry.displays) }
        catch { errorMessage = "Không sắp xếp được màn hình: \(error.localizedDescription)" }
        registry.scheduleReload()
    }

    // MARK: Tắt hẳn màn

    var builtInDisabled: DisabledDisplay? { disabledDisplays.first(where: \.isBuiltIn) }

    /// Công cụ "Tắt màn tích hợp" chỉ hiện khi tắt được (còn màn khác đang bật) hoặc đang tắt (để bật lại).
    var canToggleBuiltIn: Bool {
        guard DisplayPowerService.isAvailable else { return false }
        if builtInDisabled != nil { return true }
        guard let mac = registry.displays.first(where: \.isBuiltIn) else { return false }
        return DisplayDisabling.canDisable(mac.id, active: registry.displays.map(\.id))
    }

    func setBuiltInEnabled(_ on: Bool) {
        if on {
            if let d = builtInDisabled { enable(d.id) }
        } else if let mac = registry.displays.first(where: \.isBuiltIn) {
            disable(mac)
        }
    }

    /// Tắt hẳn một màn, như gập máy. Không đếm ngược tự hoàn tác: màn còn lại vẫn dùng bình thường, và
    /// thanh "Giữ?" nằm trong popover — popover đóng khi bấm ra ngoài nên người dùng không kịp thấy,
    /// màn tự sáng lại sau 15 giây (lỗi đã gặp). An toàn nằm ở `checkDisabledDisplays` và lúc thoát app.
    func disable(_ d: DisplaySnapshot) {
        guard DisplayDisabling.canDisable(d.id, active: registry.displays.map(\.id)) else {
            errorMessage = LuminaError.lastDisplay.localizedDescription
            return
        }
        willReconfigure()
        if pending != nil { revertPending() }     // đang chờ xác nhận thay đổi khác: hoàn tác trước
        do {
            try DisplayPowerService.setEnabled(d.id, false)
            disabledDisplays.append(DisabledDisplay(id: d.id, name: d.name, isBuiltIn: d.isBuiltIn))
        } catch {
            errorMessage = "Không tắt được \(d.isBuiltIn ? "màn tích hợp" : d.name): \(error.localizedDescription)"
        }
        registry.scheduleReload()
    }

    func enable(_ id: CGDirectDisplayID) {
        willReconfigure()
        do {
            try DisplayPowerService.setEnabled(id, true)
            disabledDisplays.removeAll { $0.id == id }
        } catch {
            errorMessage = "Không bật lại được màn hình: \(error.localizedDescription)"
        }
        registry.scheduleReload()
    }

    private func reenableAllDisplays() {
        for d in disabledDisplays { try? DisplayPowerService.setEnabled(d.id, true) }
        disabledDisplays = []
    }

    /// Sau mỗi lần cấu hình màn: quên màn đã sáng lại từ ngoài Lumina; không còn màn nào bật
    /// (vd rút màn ngoài khi màn tích hợp đang tắt) thì bật lại ngay để máy không tối đen.
    private func checkDisabledDisplays() {
        let active = registry.displays.map(\.id)
        if let woke = wokeAt, Date().timeIntervalSince(woke) < 30 {
            // Chỉ chờ lần reload sau khi tắt lại được; lỗi thì để màn sáng (quên nó) chứ không thử lặp mãi.
            let again = DisplayDisabling.toDisableAgainAfterWake(disabledDisplays, active: active)
                .filter { (try? DisplayPowerService.setEnabled($0.id, false)) != nil }
            if !again.isEmpty { registry.scheduleReload(); return }
        }
        let online = active + registry.mirroring
        disabledDisplays = DisplayDisabling.stillDisabled(disabledDisplays, online: online)
        for d in DisplayDisabling.mustReenable(active: active, disabled: disabledDisplays) {
            enable(d.id)
        }
    }

    private static func loadDisabled() -> [DisabledDisplay] {
        guard let data = UserDefaults.standard.data(forKey: "disabledDisplays") else { return [] }
        return (try? JSONDecoder().decode([DisabledDisplay].self, from: data)) ?? []
    }

    func keepPending() { finishPending() }

    func revertPending() {
        guard let p = pending else { return }
        willReconfigure()
        finishPending()
        guard registry.display(p.displayID) != nil else { return }
        do {
            switch p.revert {
            case .mode(let id): try modeService.apply(modeID: id, to: p.displayID)
            case .rotation(let degrees): try MonitorPanel.setRotation(p.displayID, degrees: degrees)
            }
            arrangementToRestore = (p.arrangement, Date().addingTimeInterval(5))
        } catch { errorMessage = error.localizedDescription }
        registry.scheduleReload()
    }

    private func finishPending() {
        pending = nil
        ticker?.invalidate()
        ticker = nil
    }

    /// Đếm ngược chạy trong AppState, không phụ thuộc popover có mở hay không.
    private func startTicker() {
        ticker?.invalidate()
        now = Date()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let p = self.pending else { return }
                self.now = Date()
                if p.timer.isExpired(at: self.now) { self.revertPending() }
            }
        }
    }
}
