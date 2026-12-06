import AppKit
import LedgeCore
import SwiftUI

@MainActor
protocol ShelfHost: AnyObject {
    func resize(to size: CGSize)
    func closeShelf()
    func toggleQuickLook()
    func dragEnded(urls: [URL], operation: NSDragOperation)
    func dock(_ edge: ShelfSnapping.Edge?)
}

/// Kệ nổi: một khối kính chứa các file, phía dưới là hàng Instant Actions khi đang kéo thả
/// (hoặc các hành động vừa dùng khi giữ ⌥).
struct ShelfView: View {
    @ObservedObject var shelf: Shelf
    @ObservedObject var manager: ShelfManager
    weak var host: (any ShelfHost)?
    @AppStorage(Prefs.showInstantActions) private var actionsPref = true

    private var cardWidth: CGFloat { shelf.expanded ? 540 : 214 }

    private var instant: [ShelfAction] { Actions.instant.prefix(5).map { $0 } }
    private var recent: [ShelfAction] { Actions.recent.prefix(4).map { $0 } }

    private var showActions: Bool {
        actionsPref && !shelf.expanded && !instant.isEmpty && !showRecent
            && (manager.isDraggingFiles || shelf.actionsLingering || shelf.targeted)
    }
    private var showRecent: Bool { shelf.optionHeld && !recent.isEmpty && !shelf.items.isEmpty }

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            VStack(spacing: 10) {
                card
                if showActions {
                    InstantActionsRow(shelf: shelf, actions: instant)
                        .frame(width: cardWidth)
                        .transition(.opacity.combined(with: .offset(y: -10)))
                }
                if showRecent {
                    RecentActionsRow(shelf: shelf, actions: recent)
                        .frame(width: max(cardWidth, 214))
                        .transition(.opacity.combined(with: .offset(y: -10)))
                }
            }
        }
        .padding(ShelfSnapping.inset)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { host?.resize(to: $0) }
        .animation(.smooth(duration: 0.28), value: showActions)
        .animation(.smooth(duration: 0.2), value: showRecent)
        .animation(.smooth(duration: 0.32), value: shelf.expanded)
        .animation(.smooth(duration: 0.2), value: shelf.items.count)
    }

    private var glass: Glass {
        shelf.color.map { .regular.tint($0.color.opacity(0.3)) } ?? .regular
    }

    private var card: some View {
        VStack(spacing: 8) {
            header
            if shelf.expanded {
                ExpandedShelf(shelf: shelf, host: host)
            } else {
                CollapsedShelf(shelf: shelf, host: host)
            }
        }
        .padding(10)
        .frame(width: cardWidth)
        .overlay {
            if let busy = shelf.busy {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(busy).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.center)
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background.opacity(0.35), in: .rect(cornerRadius: 26))
            }
        }
        .overlay(alignment: .bottom) {
            if let notice = shelf.notice {
                Text(notice)
                    .font(.system(size: 11, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(8)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.smooth(duration: 0.2), value: shelf.notice)
        .overlay {
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(shelf.targeted ? 1 : 0)
        }
        .glassEffect(glass, in: .rect(cornerRadius: 26))
        .onDrop(of: Drops.acceptedTypes, isTargeted: $shelf.targeted) { providers in
            Task { @MainActor in
                let urls = await Drops.urls(from: providers)
                guard !urls.isEmpty else { return }
                manager.received(urls, on: shelf)
            }
            return true
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            CircleButton(symbol: shelf.pinned ? "pin.fill" : "pin", active: shelf.pinned, tint: shelf.color?.color,
                         help: shelf.pinned ? L("Unpin shelf") : L("Pin shelf (keep open when emptied)")) {
                shelf.pinned.toggle()
            }
            Spacer(minLength: 0)
            Text(shelf.items.isEmpty ? L("New Shelf") : shelf.summary)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            CircleButton(symbol: "xmark", help: L("Close shelf")) { host?.closeShelf() }
        }
        .frame(height: 26)
        .background {
            // Kéo phần đầu kệ để di chuyển cửa sổ.
            Color.clear.contentShape(.rect).gesture(WindowDragGesture())
        }
    }
}

struct CircleButton: View {
    let symbol: String
    var active = false
    var tint: Color?
    var help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.secondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(active ? (tint ?? Color.accentColor) : Color.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Kệ thu gọn: chồng ảnh thu nhỏ

private struct CollapsedShelf: View {
    @ObservedObject var shelf: Shelf
    weak var host: (any ShelfHost)?

    var body: some View {
        if shelf.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 26, weight: .medium))
                Text(L("Drop here")).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(shelf.color?.color ?? Color.accentColor)
            .frame(maxWidth: .infinity)
            .frame(height: 160)
            .background {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder((shelf.color?.color ?? Color.accentColor).opacity(0.8),
                                  style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .background((shelf.color?.color ?? Color.accentColor).opacity(0.08), in: .rect(cornerRadius: 18))
            }
        } else {
            VStack(spacing: 6) {
                stack
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .bottomTrailing) {
                        if shelf.items.count > 1 {
                            Text("\(shelf.items.count)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .frame(minWidth: 24, minHeight: 24)
                                .background(Capsule().fill(shelf.color?.color ?? Color.accentColor))
                                .padding(.trailing, 18)
                        }
                    }
                    .overlay {
                        DragSource(
                            urls: { shelf.urls },
                            preview: { shelf.items.last.flatMap { Thumbnails.shared.cached($0.url) } },
                            onClick: { _ in shelf.expanded = true },
                            onDoubleClick: { shelf.expanded = true },
                            menu: { ShelfMenus.itemMenu(shelf, items: shelf.items, host: host, wholeShelf: true) },
                            onEnded: { urls, op in host?.dragEnded(urls: urls, operation: op) }
                        )
                        .help(L("Drag to move everything out · Click to expand"))
                    }
                Text(shelf.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 6)
            }
        }
    }

    private var stack: some View {
        let top = Array(shelf.items.suffix(3))
        let angles: [Double] = top.count == 1 ? [0] : (top.count == 2 ? [-7, 0] : [-9, 7, 0])
        return ZStack {
            ForEach(Array(top.enumerated()), id: \.element.id) { index, item in
                ThumbnailView(url: item.url)
                    .frame(width: 108, height: 120)
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
                    .rotationEffect(.degrees(angles[index]))
            }
        }
    }
}

// MARK: - Kệ mở rộng: lưới hoặc danh sách

private struct ExpandedShelf: View {
    @ObservedObject var shelf: Shelf
    weak var host: (any ShelfHost)?

    private var nameBinding: Binding<String> {
        Binding(get: { shelf.displayName }, set: { shelf.customName = $0 })
    }

    private var contentHeight: CGFloat {
        let n = shelf.items.count
        switch shelf.layout {
        case .grid:
            let rows = max(1, Int(ceil(Double(n) / 4)))
            return CGFloat(rows) * 128 + CGFloat(rows - 1) * 10
        case .list:
            return CGFloat(max(n, 1)) * 42
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField(L("Shelf name"), text: nameBinding)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .bold))
                Picker(L("Layout"), selection: $shelf.layout) {
                    Image(systemName: "square.grid.2x2").tag(ShelfLayout.grid)
                    Image(systemName: "list.bullet").tag(ShelfLayout.list)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 80)
                Menu {
                    Picker(L("Sort By"), selection: $shelf.sort) {
                        ForEach(ShelfSort.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L("Sort"))
                ShareLink(items: shelf.selectedOrAll.map(\.url)) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.borderless)
                .help(L("Share"))
                CircleButton(symbol: "chevron.up", help: L("Collapse")) { shelf.expanded = false }
            }

            ScrollView {
                switch shelf.layout {
                case .grid:
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(shelf.sortedItems) { item in cell(item) }
                    }
                case .list:
                    LazyVStack(spacing: 2) {
                        ForEach(shelf.sortedItems) { item in row(item) }
                    }
                }
            }
            .scrollIndicators(.automatic)
            .frame(height: min(contentHeight, 390))

            HStack {
                Text(shelf.selection.isEmpty ? shelf.summary
                     : LF("%@ · %d selected", itemsLabel(shelf.items.count), shelf.selection.count))
                Spacer()
                Text(L("Space Quick Look · ⌫ Remove · ⌥ Recent actions"))
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
        }
    }

    private func isSelected(_ item: ShelfItem) -> Bool { shelf.selection.contains(item.id) }

    private func cell(_ item: ShelfItem) -> some View {
        VStack(spacing: 4) {
            ThumbnailView(url: item.url)
                .frame(width: 96, height: 76)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
            Text(item.name)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(detail(item))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .frame(height: 128)
        .background(selectionBackground(item, radius: 14))
        .overlay { dragSource(item) }
    }

    private func row(_ item: ShelfItem) -> some View {
        HStack(spacing: 10) {
            ThumbnailView(url: item.url).frame(width: 30, height: 30)
            Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(detail(item)).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(selectionBackground(item, radius: 10))
        .overlay { dragSource(item) }
    }

    private func selectionBackground(_ item: ShelfItem, radius: CGFloat) -> some View {
        let tint = shelf.color?.color ?? Color.accentColor
        return RoundedRectangle(cornerRadius: radius)
            .fill(isSelected(item) ? tint.opacity(0.22) : Color.primary.opacity(0.04))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(tint.opacity(isSelected(item) ? 0.6 : 0), lineWidth: 1)
            }
    }

    private func detail(_ item: ShelfItem) -> String {
        if let size = item.size { return ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }
        return item.kind
    }

    private func dragSource(_ item: ShelfItem) -> some View {
        DragSource(
            urls: {
                isSelected(item) ? shelf.items.filter { shelf.selection.contains($0.id) }.map(\.url) : [item.url]
            },
            preview: { Thumbnails.shared.cached(item.url) },
            onClick: { mods in shelf.select(item, modifiers: mods) },
            onDoubleClick: { NSWorkspace.shared.open(item.url) },
            menu: {
                if !isSelected(item) { shelf.selection = [item.id] }
                return ShelfMenus.itemMenu(shelf, items: shelf.selectedOrAll, host: host, wholeShelf: false)
            },
            onEnded: { urls, op in host?.dragEnded(urls: urls, operation: op) }
        )
    }
}
