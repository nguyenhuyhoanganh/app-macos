import Foundation
import LedgeCore

/// Khoá UserDefaults dùng chung cho @AppStorage và code AppKit.
enum Prefs {
    static let shakeEnabled = "shakeEnabled"
    static let shakeSensitivity = "shakeSensitivity"
    static let closeWhenEmptied = "closeWhenEmptied"
    static let showInstantActions = "showInstantActions"
    static let placement = "placement"
    static let recentShelves = "recentShelves"

    static func register() {
        UserDefaults.standard.register(defaults: [
            shakeEnabled: true,
            shakeSensitivity: 3,
            closeWhenEmptied: true,
            showInstantActions: true,
            placement: ShelfPlacement.Mode.nearCursor.rawValue,
        ])
    }

    private static var d: UserDefaults { .standard }
    static var isShakeEnabled: Bool { d.bool(forKey: shakeEnabled) }
    static var sensitivity: Int { d.integer(forKey: shakeSensitivity) }
    static var closesWhenEmptied: Bool { d.bool(forKey: closeWhenEmptied) }
    static var showsInstantActions: Bool { d.bool(forKey: showInstantActions) }
    static var placementMode: ShelfPlacement.Mode {
        ShelfPlacement.Mode(rawValue: d.string(forKey: placement) ?? "") ?? .nearCursor
    }
}
