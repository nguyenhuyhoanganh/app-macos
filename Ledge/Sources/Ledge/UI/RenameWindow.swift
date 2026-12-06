import AppKit
import LedgeCore
import SwiftUI

/// Đổi tên một file, hoặc đổi tên hàng loạt kiểu Finder (thay chữ / thêm chữ / đánh số).
@MainActor
enum RenameWindow {
    static func run(items: [ShelfItem], shelf: Shelf) async -> Bool {
        let model = RenameModel(items: items)
        let ok = await Prompt.ask(title: items.count == 1 ? L("Rename") : LF("Rename %d Items", items.count),
                                  okTitle: L("Rename"), width: items.count == 1 ? 380 : 520,
                                  canSubmit: { model.problems.isEmpty && model.changed }) {
            RenameView(model: model)
        }
        guard ok else { return false }
        var moves: [UUID: URL] = [:]
        var failures = 0
        for (item, name) in zip(items, model.newNames) where name != item.name {
            let dest = item.url.deletingLastPathComponent().appendingPathComponent(name)
            do {
                try FileManager.default.moveItem(at: item.url, to: dest)
                moves[item.id] = dest
            } catch {
                failures += 1
            }
        }
        shelf.replace(moves)
        if failures > 0 {
            NSSound.beep()
            shelf.flash(LF("%d items couldn't be renamed", failures))
        }
        return true
    }
}

@MainActor
private final class RenameModel: ObservableObject {
    enum Mode: String, CaseIterable { case replace, add, format }
    let items: [ShelfItem]
    @Published var single: String
    @Published var mode: Mode = .format
    @Published var find = ""
    @Published var replaceWith = ""
    @Published var addText = ""
    @Published var addAtStart = false
    @Published var base = ""
    @Published var start = 1
    @Published var digits = 1
    @Published var numberFirst = false

    init(items: [ShelfItem]) {
        self.items = items
        single = items.first?.name ?? ""
        base = items.first.map { $0.url.deletingPathExtension().lastPathComponent } ?? ""
        if items.count > 1 { mode = .format }
    }

    var rule: BatchRename {
        switch mode {
        case .replace: .replace(find: find, with: replaceWith, caseSensitive: false)
        case .add: .add(text: addText, atStart: addAtStart)
        case .format: .format(base: base, start: start, digits: digits, numberFirst: numberFirst)
        }
    }

    var newNames: [String] {
        items.count == 1 ? [single.trimmingCharacters(in: .whitespaces)] : rule.newNames(for: items.map(\.name))
    }

    var changed: Bool { zip(items, newNames).contains { $0.name != $1 } }

    /// Lỗi theo dòng: trùng trong lô, ký tự không hợp lệ, hoặc trùng file có sẵn trong thư mục.
    var problems: [Int: String] {
        var p = BatchRename.problems(in: newNames)
        for (i, (item, name)) in zip(items, newNames).enumerated() where name != item.name && p[i] == nil {
            let dest = item.url.deletingLastPathComponent().appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: dest.path),
               dest.path.lowercased() != item.url.path.lowercased() { p[i] = "exists" }
        }
        return p
    }

    static func message(_ code: String) -> String {
        switch code {
        case "empty": L("Name is empty")
        case "invalid": L("Name can't contain “/” or “:”")
        case "hidden": L("Name can't start with a dot")
        case "duplicate": L("Two items would get the same name")
        case "exists": L("A file with this name already exists")
        default: code
        }
    }
}

private struct RenameView: View {
    @ObservedObject var model: RenameModel

    var body: some View {
        if model.items.count == 1 {
            VStack(alignment: .leading, spacing: 8) {
                TextField(L("Name"), text: $model.single)
                    .textFieldStyle(.roundedBorder)
                if let problem = model.problems[0] {
                    Text(RenameModel.message(problem)).font(.caption).foregroundStyle(.red)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Picker("", selection: $model.mode) {
                    Text(L("Replace Text")).tag(RenameModel.Mode.replace)
                    Text(L("Add Text")).tag(RenameModel.Mode.add)
                    Text(L("Format")).tag(RenameModel.Mode.format)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Form {
                    switch model.mode {
                    case .replace:
                        TextField(L("Find"), text: $model.find)
                        TextField(L("Replace with"), text: $model.replaceWith)
                    case .add:
                        TextField(L("Text"), text: $model.addText)
                        Picker(L("Position"), selection: $model.addAtStart) {
                            Text(L("After name")).tag(false)
                            Text(L("Before name")).tag(true)
                        }
                    case .format:
                        TextField(L("Custom name"), text: $model.base)
                        Stepper(value: $model.start, in: 0...99_999) { LabeledContent(L("Start numbers at"), value: "\(model.start)") }
                        Picker(L("Digits"), selection: $model.digits) {
                            ForEach(1...5, id: \.self) { Text(String(repeating: "0", count: $0 - 1) + "1").tag($0) }
                        }
                        Picker(L("Number"), selection: $model.numberFirst) {
                            Text(L("After name")).tag(false)
                            Text(L("Before name")).tag(true)
                        }
                    }
                }
                .formStyle(.columns)
                Text(L("Preview")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(zip(model.items, model.newNames).enumerated()), id: \.offset) { i, pair in
                            HStack(spacing: 6) {
                                Text(pair.0.name).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                                Text(pair.1).lineLimit(1).truncationMode(.middle)
                                    .foregroundStyle(model.problems[i] == nil ? Color.primary : Color.red)
                                    .help(model.problems[i].map(RenameModel.message) ?? "")
                            }
                            .font(.system(size: 12))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(CGFloat(model.items.count) * 20 + 8, 180))
            }
        }
    }
}
