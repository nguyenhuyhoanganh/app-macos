import AppKit
import SwiftUI

/// Hộp thoại nhỏ (panel nổi) để hỏi tham số cho một hành động, dùng async/await.
@MainActor
enum Prompt {
    private static var open: [NSPanel] = []

    /// Hiện `content` trong panel có nút OK/Huỷ; trả về `true` khi bấm OK.
    static func ask<Content: View>(title: String, okTitle: String = L("OK"), width: CGFloat = 380,
                                   canSubmit: @escaping () -> Bool = { true },
                                   @ViewBuilder content: () -> Content) async -> Bool {
        await withCheckedContinuation { cont in
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 200),
                                styleMask: [.titled, .closable, .fullSizeContentView],
                                backing: .buffered, defer: false)
            panel.title = title
            panel.titlebarAppearsTransparent = true
            panel.level = .floating
            panel.isReleasedWhenClosed = false
            var finished = false
            let finish: (Bool) -> Void = { ok in
                guard !finished else { return }
                finished = true
                panel.orderOut(nil)
                open.removeAll { $0 === panel }
                cont.resume(returning: ok)
            }
            let root = PromptChrome(okTitle: okTitle, canSubmit: canSubmit, finish: finish, content: content())
                .frame(width: width)
            panel.contentViewController = NSHostingController(rootView: root)
            let closer = PanelCloseObserver(panel: panel) { finish(false) }
            objc_setAssociatedObject(panel, &PanelCloseObserver.key, closer, .OBJC_ASSOCIATION_RETAIN)
            open.append(panel)
            panel.center()
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
        }
    }

    /// Hỏi một dòng chữ (vd. chữ chú thích trên ảnh).
    static func text(title: String, message: String, initial: String = "") async -> String? {
        let model = TextModel(value: initial)
        let ok = await ask(title: title, canSubmit: { !model.value.isEmpty }) {
            TextPromptView(message: message, model: model)
        }
        return ok ? model.value : nil
    }
}

@MainActor
private final class TextModel: ObservableObject {
    @Published var value: String
    init(value: String) { self.value = value }
}

private struct TextPromptView: View {
    let message: String
    @ObservedObject var model: TextModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).font(.callout).foregroundStyle(.secondary)
            TextField("", text: $model.value).textFieldStyle(.roundedBorder)
        }
    }
}

private struct PromptChrome<Content: View>: View {
    let okTitle: String
    let canSubmit: () -> Bool
    let finish: (Bool) -> Void
    let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            content
            HStack {
                Spacer()
                Button(L("Cancel")) { finish(false) }
                    .keyboardShortcut(.cancelAction)
                Button(okTitle) { if canSubmit() { finish(true) } }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .padding(.top, 14)
    }
}

/// Bấm nút đóng (x) của panel = Huỷ.
final class PanelCloseObserver: NSObject {
    nonisolated(unsafe) static var key = 0
    private var token: NSObjectProtocol?

    init(panel: NSWindow, onClose: @escaping @MainActor () -> Void) {
        super.init()
        token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel,
                                                       queue: .main) { _ in
            MainActor.assumeIsolated { onClose() }
        }
    }

    deinit { if let token { NotificationCenter.default.removeObserver(token) } }
}
