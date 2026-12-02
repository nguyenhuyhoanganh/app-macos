import CoreGraphics

/// Tắt hẳn / bật lại một màn (màn biến khỏi macOS như khi gập MacBook, không chỉ tối đi).
/// Có hiệu lực tới khi đăng xuất (`.forSession`): khởi động lại máy thì màn tự sáng lại.
@MainActor
enum DisplayPowerService {
    static var isAvailable: Bool { PrivateAPI.configureDisplayEnabled != nil }

    static func setEnabled(_ id: CGDirectDisplayID, _ on: Bool) throws {
        guard let configure = PrivateAPI.configureDisplayEnabled else { throw LuminaError.displayPowerUnavailable }
        var config: CGDisplayConfigRef?
        var err = CGBeginDisplayConfiguration(&config)
        guard err == .success, let config else { throw LuminaError.configuration(err) }
        err = configure(config, id, on)
        guard err == .success else { CGCancelDisplayConfiguration(config); throw LuminaError.configuration(err) }
        err = CGCompleteDisplayConfiguration(config, .forSession)
        guard err == .success else { throw LuminaError.configuration(err) }
    }
}
