import AppIntents
import SwiftUI
import WidgetKit

// Widget "Kệ gần đây" và Control "Kệ mới" của Ledge.
// Widget chạy trong sandbox; app chính ghi ~/Library/Application Support/Ledge/widget.json
// (widget được quyền đọc đúng thư mục này qua entitlement), bấm vào mục thì mở `ledge://…`.

struct RecentShelfItem: Codable, Identifiable {
    var id: UUID
    var name: String
    var count: Int
    var closedAt: Date
    var color: String?
}

struct ShelvesEntry: TimelineEntry {
    let date: Date
    let shelves: [RecentShelfItem]
}

struct ShelvesProvider: TimelineProvider {
    private var fileURL: URL {
        // Trong sandbox, NSHomeDirectory() là thư mục container; lấy thư mục home thật.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Ledge/widget.json")
    }

    private func load() -> [RecentShelfItem] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([RecentShelfItem].self, from: data)) ?? []
    }

    func placeholder(in context: Context) -> ShelvesEntry {
        ShelvesEntry(date: .now, shelves: [
            RecentShelfItem(id: UUID(), name: "Screenshots", count: 4, closedAt: .now, color: "blue"),
            RecentShelfItem(id: UUID(), name: "Downloads", count: 2, closedAt: .now, color: "orange"),
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (ShelvesEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : ShelvesEntry(date: .now, shelves: load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShelvesEntry>) -> Void) {
        // App chính gọi reloadAllTimelines khi danh sách đổi, nên không cần tự làm mới định kỳ.
        completion(Timeline(entries: [ShelvesEntry(date: .now, shelves: load())], policy: .never))
    }
}

private func swatch(_ name: String?) -> Color {
    switch name {
    case "purple": .purple
    case "pink": .pink
    case "red": .red
    case "orange": .orange
    case "yellow": .yellow
    case "green": .green
    case "teal": .teal
    case "graphite": .gray
    default: .blue
    }
}

struct RecentShelvesView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ShelvesEntry

    private var limit: Int { family == .systemLarge ? 7 : (family == .systemMedium ? 3 : 2) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Recent Shelves", systemImage: "tray.2")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if family != .systemSmall {
                    Link(destination: URL(string: "ledge://new")!) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 16))
                    }
                }
            }
            if entry.shelves.isEmpty {
                Spacer()
                Text("No recent shelves").font(.callout).foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(entry.shelves.prefix(limit)) { shelf in
                    Link(destination: URL(string: "ledge://reopen?id=\(shelf.id.uuidString)")!) {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 4).fill(swatch(shelf.color).gradient).frame(width: 16, height: 20)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(shelf.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                Text(shelf.closedAt, style: .relative).font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Text("\(shelf.count)").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "ledge://reopen"))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct RecentShelvesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RecentShelves", provider: ShelvesProvider()) { entry in
            RecentShelvesView(entry: entry)
        }
        .configurationDisplayName("Recent Shelves")
        .description("Reopen shelves you closed recently.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Nút Control Center / thanh menu: mở một kệ mới.
struct NewShelfControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.hoanganh.ledge.newshelf") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "ledge://new")!)) {
                Label("New Shelf", systemImage: "tray.and.arrow.down")
            }
        }
        .displayName("New Ledge Shelf")
        .description("Open an empty Ledge shelf.")
    }
}

@main
struct LedgeWidgetBundle: WidgetBundle {
    var body: some Widget {
        RecentShelvesWidget()
        NewShelfControl()
    }
}
