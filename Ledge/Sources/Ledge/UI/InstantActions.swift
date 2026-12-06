import AppKit
import SwiftUI

/// Hàng ô hành động dưới kệ: thả file lên một ô để chạy, hoặc bấm để chạy cho các mục trên kệ.
/// Ô nào hiện là do người dùng chọn trong Settings › Actions.
struct InstantActionsRow: View {
    @ObservedObject var shelf: Shelf
    let actions: [ShelfAction]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(actions) { action in
                ActionTile(action: action, shelf: shelf)
            }
        }
    }
}

/// Giữ ⌥ khi kệ đang được chọn: các hành động vừa dùng, bấm để chạy lại.
struct RecentActionsRow: View {
    @ObservedObject var shelf: Shelf
    let actions: [ShelfAction]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Recent Actions"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 6)
            HStack(spacing: 6) {
                ForEach(actions) { action in
                    ActionTile(action: action, shelf: shelf, acceptsDrops: false)
                }
            }
        }
    }
}

private struct ActionTile: View {
    let action: ShelfAction
    @ObservedObject var shelf: Shelf
    var acceptsDrops = true
    @ViewState private var targeted = false

    var body: some View {
        Button {
            Actions.run(action, on: shelf.selectedOrAll, shelf: shelf)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: action.symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.tint)
                Text(action.tileTitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 2)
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
        .onDrop(of: acceptsDrops ? Drops.acceptedTypes : [], isTargeted: $targeted) { providers in
            Task { @MainActor in
                let urls = await Drops.urls(from: providers)
                Actions.run(action, urls: urls, shelf: shelf)
            }
            return true
        }
    }
}
