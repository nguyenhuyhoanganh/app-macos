import AppKit
import SwiftUI

enum InstantAction: String, CaseIterable, Identifiable {
    case airDrop, zip, copy, reveal
    var id: String { rawValue }

    var title: String {
        switch self {
        case .airDrop: "AirDrop"
        case .zip: "Zip"
        case .copy: "Copy"
        case .reveal: "Reveal"
        }
    }

    var symbol: String {
        switch self {
        case .airDrop: "dot.radiowaves.up.forward"
        case .zip: "doc.zipper"
        case .copy: "doc.on.doc"
        case .reveal: "folder"
        }
    }

    @MainActor
    func perform(on urls: [URL], shelf: Shelf) {
        guard !urls.isEmpty else { return }
        switch self {
        case .airDrop:
            NSApp.activate()
            NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
        case .copy:
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects(urls as [NSURL])
        case .reveal:
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        case .zip:
            shelf.busy = "Compressing…"
            Task.detached {
                let result = try? Archiver.zip(urls)
                await MainActor.run {
                    shelf.busy = nil
                    if let result { shelf.add([result]) } else { NSSound.beep() }
                }
            }
        }
    }
}

/// Hàng ô hành động dưới kệ: thả file lên một ô để chạy, hoặc bấm để chạy cho các mục trên kệ.
struct InstantActionsRow: View {
    @ObservedObject var shelf: Shelf

    var body: some View {
        HStack(spacing: 6) {
            ForEach(InstantAction.allCases) { action in
                ActionTile(action: action, shelf: shelf)
            }
        }
    }
}

private struct ActionTile: View {
    let action: InstantAction
    @ObservedObject var shelf: Shelf
    @ViewState private var targeted = false

    var body: some View {
        Button {
            action.perform(on: shelf.selectedOrAll.map(\.url), shelf: shelf)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: action.symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.tint)
                Text(action.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .glassEffect(targeted ? .regular.tint(.accentColor.opacity(0.45)).interactive() : .regular.interactive(),
                     in: .rect(cornerRadius: 20))
        .scaleEffect(targeted ? 1.06 : 1)
        .animation(.spring(duration: 0.25), value: targeted)
        .help(action.title)
        .onDrop(of: Drops.acceptedTypes, isTargeted: $targeted) { providers in
            Task { @MainActor in
                let urls = await Drops.urls(from: providers)
                action.perform(on: urls, shelf: shelf)
            }
            return true
        }
    }
}
