import AppKit
import PDFKit
import UniformTypeIdentifiers

@MainActor
enum ShareActions {
    static let all: [ShelfAction] = [
        ShelfAction(id: "airdrop", titleKey: "AirDrop", symbol: "dot.radiowaves.up.forward", group: .share) { items, _ in
            NSApp.activate()
            NSSharingService(named: .sendViaAirDrop)?.perform(withItems: items.map(\.url))
            return .done
        },
        ShelfAction(id: "copy", titleKey: "Copy", symbol: "doc.on.doc", group: .share) { items, shelf in
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects(items.map { $0.url as NSURL })
            shelf.flash(L("Copied to clipboard"))
            return .done
        },
        ShelfAction(id: "copyPath", titleKey: "Copy Path", symbol: "link", group: .share) { items, shelf in
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(items.map(\.url.path).joined(separator: "\n"), forType: .string)
            shelf.flash(L("Path copied"))
            return .done
        },
        ShelfAction(id: "reveal", titleKey: "Reveal", symbol: "folder", group: .share) { items, _ in
            NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url))
            return .done
        },
        ShelfAction(id: "mail", titleKey: "Mail", symbol: "envelope", group: .share) { items, _ in
            NSApp.activate()
            NSSharingService(named: .composeEmail)?.perform(withItems: items.map(\.url))
            return .done
        },
    ]
}

@MainActor
enum FileActions {
    static let all: [ShelfAction] = [
        ShelfAction(id: "zip", titleKey: "Zip", symbol: "doc.zipper", group: .file, long: true) { items, _ in
            let urls = items.map(\.url)
            let out = try await Task.detached { try Archiver.zip(urls) }.value
            return .outputs([out])
        },
        ShelfAction(id: "rename", titleKey: "Rename…", symbol: "pencil", group: .file) { items, shelf in
            await RenameWindow.run(items: items, shelf: shelf) ? .done : .cancelled
        },
        ShelfAction(id: "moveTo", titleKey: "Move to Folder…", symbol: "folder.badge.plus", group: .file) { items, shelf in
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.prompt = L("Move Here")
            panel.message = LF("Move %@ to…", itemsLabel(items.count))
            NSApp.activate()
            guard panel.runModal() == .OK, let dir = panel.url else { return .cancelled }
            var moves: [UUID: URL] = [:]
            for item in items {
                let dest = FileNamingBridge.unique(in: dir, for: item.url)
                try FileManager.default.moveItem(at: item.url, to: dest)
                moves[item.id] = dest
            }
            shelf.replace(moves)
            shelf.flash(LF("Moved to “%@”", dir.lastPathComponent))
            return .done
        },
        ShelfAction(id: "trash", titleKey: "Move to Trash", symbol: "trash", group: .file) { items, shelf in
            for item in items { try FileManager.default.trashItem(at: item.url, resultingItemURL: nil) }
            shelf.remove(ids: Set(items.map(\.id)))
            NSSound(named: "Funk")?.play()
            return .done
        },
        ShelfAction(id: "info", titleKey: "Get Info", symbol: "info.circle", group: .file) { items, _ in
            InfoWindow.show(items: items)
            return .done
        },
        ShelfAction(id: "copyText", titleKey: "Copy Text Content", symbol: "text.quote", group: .file,
                    accepts: { $0.isText || $0.isPDF || ($0.contentType?.conforms(to: .rtf) ?? false) }) { items, shelf in
            let text = items.compactMap { TextContent.read($0.url) }.joined(separator: "\n\n")
            guard !text.isEmpty else { throw CocoaError(.fileReadUnknown) }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            shelf.flash(L("Text copied"))
            return .done
        },
    ]
}

enum FileNamingBridge {
    static func unique(in dir: URL, for source: URL) -> URL {
        let ext = source.pathExtension
        let stem = source.deletingPathExtension().lastPathComponent
        var candidate = dir.appendingPathComponent(source.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            n += 1
        }
        return candidate
    }
}

enum TextContent {
    static func read(_ url: URL) -> String? {
        if let pdf = PDFDocument(url: url) { return pdf.string }
        if let attributed = try? NSAttributedString(url: url, options: [:], documentAttributes: nil),
           ["rtf", "rtfd", "doc", "docx", "html", "htm", "webarchive", "odt"].contains(url.pathExtension.lowercased()) {
            return attributed.string
        }
        var encoding = String.Encoding.utf8
        return try? String(contentsOf: url, usedEncoding: &encoding)
    }
}

/// Danh sách app mở được file (menu "Open With").
@MainActor
enum OpenWith {
    static func menu(for urls: [URL]) -> NSMenu {
        let menu = NSMenu()
        guard let first = urls.first else { return menu }
        let defaultApp = NSWorkspace.shared.urlForApplication(toOpen: first)
        var apps = NSWorkspace.shared.urlsForApplications(toOpen: first)
        if let defaultApp { apps.removeAll { $0 == defaultApp }; apps.insert(defaultApp, at: 0) }
        for (i, app) in apps.prefix(20).enumerated() {
            let name = FileManager.default.displayName(atPath: app.path)
            let item = ClosureMenuItem(i == 0 && defaultApp != nil ? LF("%@ (default)", name) : name) {
                NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
            let icon = NSWorkspace.shared.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
            if i == 0 && defaultApp != nil { menu.addItem(.separator()) }
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(L("Other…")) {
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
            NSApp.activate()
            if panel.runModal() == .OK, let app = panel.url {
                NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
        })
        return menu
    }
}
