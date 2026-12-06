import AppKit
import UniformTypeIdentifiers

/// Share Extension "Ledge": nhận file/link/chữ từ menu Chia sẻ rồi chuyển cho app chính qua
/// `ledge://add?…`. Không có giao diện riêng, xong là đóng ngay.
@objc(ShareViewController)
final class ShareViewController: NSViewController {
    override var nibName: NSNib.Name? { nil }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Task { @MainActor in
            let url = await buildURL()
            if let url { NSWorkspace.shared.open(url) }
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    private func buildURL() async -> URL? {
        var query: [URLQueryItem] = []
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
                   let url = await loadURL(provider, type: .fileURL), url.isFileURL {
                    query.append(URLQueryItem(name: "path", value: url.path))
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                          let url = await loadURL(provider, type: .url) {
                    if url.isFileURL {
                        query.append(URLQueryItem(name: "path", value: url.path))
                    } else {
                        query.append(URLQueryItem(name: "url", value: url.absoluteString))
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let text = await loadText(provider) {
                    query.append(URLQueryItem(name: "text", value: text))
                }
            }
            if query.isEmpty, let text = item.attributedContentText?.string, !text.isEmpty {
                query.append(URLQueryItem(name: "text", value: text))
            }
        }
        guard !query.isEmpty else { return nil }
        var c = URLComponents()
        c.scheme = "ledge"
        c.host = "add"
        c.queryItems = query
        return c.url
    }

    private func loadURL(_ provider: NSItemProvider, type: UTType) async -> URL? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { value, _ in
                if let url = value as? URL { return cont.resume(returning: url) }
                if let data = value as? Data { return cont.resume(returning: URL(dataRepresentation: data, relativeTo: nil)) }
                if let s = value as? String { return cont.resume(returning: URL(string: s)) }
                cont.resume(returning: nil)
            }
        }
    }

    private func loadText(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { value, _ in
                if let s = value as? String { return cont.resume(returning: s) }
                if let data = value as? Data { return cont.resume(returning: String(data: data, encoding: .utf8)) }
                if let a = value as? NSAttributedString { return cont.resume(returning: a.string) }
                cont.resume(returning: nil)
            }
        }
    }
}
