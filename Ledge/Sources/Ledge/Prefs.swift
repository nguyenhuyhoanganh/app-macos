import AppKit
import LedgeCore

/// Chuỗi hiển thị đã bản địa hoá (Resources/<lang>.lproj/Localizable.strings). Khoá là câu tiếng Anh.
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

/// Chuỗi định dạng đã bản địa hoá, vd. `LF("%d items", 3)`.
func LF(_ key: String, _ args: CVarArg...) -> String { String(format: L(key), arguments: args) }

/// "1 item" / "3 items" / "3 mục".
func itemsLabel(_ n: Int) -> String { n == 1 ? L("1 item") : LF("%d items", n) }

/// Phím bổ trợ giữ khi kéo để mở kệ (thay cho lắc chuột).
enum ActivationModifier: String, CaseIterable, Identifiable {
    case none, command, control, option, shift
    var id: String { rawValue }
    var flag: NSEvent.ModifierFlags? {
        switch self {
        case .none: nil
        case .command: .command
        case .control: .control
        case .option: .option
        case .shift: .shift
        }
    }
    var title: String {
        switch self {
        case .none: L("Off")
        case .command: L("⌘ Command")
        case .control: L("⌃ Control")
        case .option: L("⌥ Option")
        case .shift: L("⇧ Shift")
        }
    }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, vi
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: L("System")
        case .en: "English"
        case .vi: "Tiếng Việt"
        }
    }
}

/// Khoá UserDefaults dùng chung cho @AppStorage và code AppKit.
enum Prefs {
    // Mở kệ
    static let shakeEnabled = "shakeEnabled"
    static let shakeSensitivity = "shakeSensitivity"
    static let activationModifier = "activationModifier"
    static let notchDrop = "notchDrop"
    static let notchOnAllScreens = "notchOnAllScreens"
    static let ignoredApps = "ignoredApps"
    // Kệ
    static let placement = "placement"
    static let snapping = "snapping"
    static let retractAfterFirstDrop = "retractAfterFirstDrop"
    static let currentSpaceOnly = "currentSpaceOnly"
    static let colorShelves = "colorShelves"
    static let closeWhenEmptied = "closeWhenEmptied"
    static let closeAfterAnyDragOut = "closeAfterAnyDragOut"
    static let alwaysCopyOut = "alwaysCopyOut"
    static let showInstantActions = "showInstantActions"
    static let instantActionIDs = "instantActionIDs"
    static let recentActionIDs = "recentActionIDs"
    static let restoreShelves = "restoreShelves"
    static let outputFolder = "outputFolder"
    // App
    static let showInDock = "showInDock"
    static let language = "language"
    static let recentShelves = "recentShelves"
    // Theo dõi
    static let folderRules = "folderRules"
    static let screenshotMonitoring = "screenshotMonitoring"
    static let screenshotSameShelf = "screenshotSameShelf"
    static let screenshotCopyToClipboard = "screenshotCopyToClipboard"
    // Phím tắt
    static let globalShortcuts = "globalShortcuts"
    static let shelfShortcuts = "shelfShortcuts"

    static let defaultInstantActions = ["airdrop", "zip", "copy", "reveal"]

    static func register() {
        UserDefaults.standard.register(defaults: [
            shakeEnabled: true,
            shakeSensitivity: 3,
            activationModifier: ActivationModifier.none.rawValue,
            notchDrop: true,
            notchOnAllScreens: false,
            placement: ShelfPlacement.Mode.nearCursor.rawValue,
            snapping: true,
            retractAfterFirstDrop: false,
            currentSpaceOnly: false,
            colorShelves: false,
            closeWhenEmptied: true,
            closeAfterAnyDragOut: false,
            alwaysCopyOut: false,
            showInstantActions: true,
            instantActionIDs: defaultInstantActions,
            restoreShelves: true,
            showInDock: false,
            language: AppLanguage.system.rawValue,
            screenshotMonitoring: false,
            screenshotSameShelf: true,
            screenshotCopyToClipboard: false,
        ])
    }

    private static var d: UserDefaults { .standard }
    static var isShakeEnabled: Bool { d.bool(forKey: shakeEnabled) }
    static var sensitivity: Int { d.integer(forKey: shakeSensitivity) }
    static var modifier: ActivationModifier {
        ActivationModifier(rawValue: d.string(forKey: activationModifier) ?? "") ?? .none
    }
    static var isNotchDropEnabled: Bool { d.bool(forKey: notchDrop) }
    static var notchEverywhere: Bool { d.bool(forKey: notchOnAllScreens) }
    static var ignoredBundleIDs: [String] { d.stringArray(forKey: ignoredApps) ?? [] }
    static var placementMode: ShelfPlacement.Mode {
        ShelfPlacement.Mode(rawValue: d.string(forKey: placement) ?? "") ?? .nearCursor
    }
    static var isSnapping: Bool { d.bool(forKey: snapping) }
    static var retractsAfterFirstDrop: Bool { d.bool(forKey: retractAfterFirstDrop) }
    static var isCurrentSpaceOnly: Bool { d.bool(forKey: currentSpaceOnly) }
    static var colorsShelves: Bool { d.bool(forKey: colorShelves) }
    static var closesWhenEmptied: Bool { d.bool(forKey: closeWhenEmptied) }
    static var closesAfterAnyDragOut: Bool { d.bool(forKey: closeAfterAnyDragOut) }
    static var alwaysCopiesOut: Bool { d.bool(forKey: alwaysCopyOut) }
    static var showsInstantActions: Bool { d.bool(forKey: showInstantActions) }
    static var instantActions: [String] { d.stringArray(forKey: instantActionIDs) ?? defaultInstantActions }
    static var restoresShelves: Bool { d.bool(forKey: restoreShelves) }
    static var outputFolderURL: URL? { d.string(forKey: outputFolder).map { URL(fileURLWithPath: $0) } }
    static var isShowingInDock: Bool { d.bool(forKey: showInDock) }

    static var recentActions: [String] {
        get { d.stringArray(forKey: recentActionIDs) ?? [] }
        set { d.set(Array(newValue.prefix(4)), forKey: recentActionIDs) }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    static func encode<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { d.set(data, forKey: key) }
    }

    /// Ngôn ngữ app: ghi `AppleLanguages` trong miền của Ledge (có hiệu lực sau khi mở lại app).
    static func apply(language: AppLanguage) {
        d.set(language.rawValue, forKey: Prefs.language)
        switch language {
        case .system: d.removeObject(forKey: "AppleLanguages")
        case .en, .vi: d.set([language.rawValue], forKey: "AppleLanguages")
        }
    }

    /// Đặt lại mọi cài đặt về mặc định (giữ kệ gần đây và luật thư mục).
    static func resetAll() {
        let keep: Set<String> = [recentShelves, folderRules]
        for key in d.dictionaryRepresentation().keys where !keep.contains(key) {
            d.removeObject(forKey: key)
        }
    }
}

extension NSEvent.ModifierFlags {
    var keyModifiers: KeyModifiers {
        var m: KeyModifiers = []
        if contains(.command) { m.insert(.command) }
        if contains(.option) { m.insert(.option) }
        if contains(.control) { m.insert(.control) }
        if contains(.shift) { m.insert(.shift) }
        return m
    }
}
