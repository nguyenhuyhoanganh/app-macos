import Foundation
import LedgeCore

/// Nén file bằng `ditto` của hệ thống (giữ metadata macOS, ra .zip chuẩn).
enum Archiver {
    static func zip(_ urls: [URL]) throws -> URL {
        let dir = Drops.freshFolder()
        if urls.count == 1, let src = urls.first {
            let out = FileNaming.uniqueURL(in: dir, name: src.deletingPathExtension().lastPathComponent, ext: "zip")
            try ditto(["-c", "-k", "--sequesterRsrc", "--keepParent", src.path, out.path])
            return out
        }
        // Nhiều mục: chép (clone APFS, gần như tức thì) vào một thư mục tạm rồi nén nội dung của nó.
        let staging = dir.appendingPathComponent(".staging-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        for src in urls {
            let dest = FileNaming.uniqueURL(in: staging, name: src.deletingPathExtension().lastPathComponent,
                                            ext: src.pathExtension)
            try FileManager.default.copyItem(at: src, to: dest)
        }
        let out = FileNaming.uniqueURL(in: dir, name: "Archive", ext: "zip")
        try ditto(["-c", "-k", "--sequesterRsrc", staging.path, out.path])
        return out
    }

    private static func ditto(_ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
