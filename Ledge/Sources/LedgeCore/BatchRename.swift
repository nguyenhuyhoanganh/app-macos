import Foundation

/// Quy tắc đổi tên hàng loạt kiểu Finder. Chỉ đổi phần tên, giữ nguyên phần mở rộng.
public enum BatchRename: Equatable, Sendable {
    case replace(find: String, with: String, caseSensitive: Bool)
    case add(text: String, atStart: Bool)
    /// "Tên 1", "Tên 2"… (`digits` = số chữ số tối thiểu, vd. 3 → 001).
    case format(base: String, start: Int, digits: Int, numberFirst: Bool)

    public func newName(for name: String, index: Int) -> String {
        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        let newStem: String
        switch self {
        case let .replace(find, with, caseSensitive):
            newStem = find.isEmpty ? stem
                : stem.replacingOccurrences(of: find, with: with, options: caseSensitive ? [] : .caseInsensitive)
        case let .add(text, atStart):
            newStem = atStart ? text + stem : stem + text
        case let .format(base, start, digits, numberFirst):
            let n = String(start + index)
            let padded = String(repeating: "0", count: max(0, digits - n.count)) + n
            if base.isEmpty { newStem = padded } else { newStem = numberFirst ? "\(padded) \(base)" : "\(base) \(padded)" }
        }
        return ext.isEmpty ? newStem : "\(newStem).\(ext)"
    }

    public func newNames(for names: [String]) -> [String] {
        names.enumerated().map { newName(for: $0.element, index: $0.offset) }
    }

    /// Lỗi của một tên mới (rỗng, có "/" hoặc ":", bắt đầu bằng ".", hoặc trùng tên khác trong lô).
    public static func problems(in names: [String]) -> [Int: String] {
        var result: [Int: String] = [:]
        var seen: [String: Int] = [:]
        for (i, name) in names.enumerated() {
            let stem = (name as NSString).deletingPathExtension.trimmingCharacters(in: .whitespaces)
            if stem.isEmpty { result[i] = "empty" }
            else if name.contains("/") || name.contains(":") { result[i] = "invalid" }
            else if name.hasPrefix(".") { result[i] = "hidden" }
            let key = name.lowercased()
            if let other = seen[key] { result[i] = "duplicate"; result[other] = "duplicate" } else { seen[key] = i }
        }
        return result
    }
}
