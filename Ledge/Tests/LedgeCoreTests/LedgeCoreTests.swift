import CoreGraphics
import Foundation
import Testing
@testable import LedgeCore

@Suite struct ShakeDetectorTests {
    /// Quét chuột qua lại theo trục x: mỗi đoạn `amplitude` px, `steps` mẫu, cách nhau `dt` giây.
    private func feed(_ d: inout ShakeDetector, swings: Int, amplitude: CGFloat, steps: Int = 6,
                      dt: TimeInterval = 0.012, axis: KeyPath<CGPoint, CGFloat> = \.x) -> Bool {
        var t: TimeInterval = 0
        var x: CGFloat = 500
        var fired = false
        for s in 0..<swings {
            let dir: CGFloat = s.isMultiple(of: 2) ? 1 : -1
            for _ in 0..<steps {
                x += dir * amplitude / CGFloat(steps)
                t += dt
                let p = axis == \CGPoint.x ? CGPoint(x: x, y: 300) : CGPoint(x: 300, y: x)
                if d.add(p, at: t) { fired = true }
            }
        }
        return fired
    }

    @Test func quickBackAndForthIsAShake() {
        var d = ShakeDetector(sensitivity: 3)
        #expect(feed(&d, swings: 6, amplitude: 80))
    }

    @Test func verticalShakeCountsToo() {
        var d = ShakeDetector(sensitivity: 3)
        #expect(feed(&d, swings: 6, amplitude: 80, axis: \.y))
    }

    @Test func straightDragIsNotAShake() {
        var d = ShakeDetector(sensitivity: 5)
        var fired = false
        for i in 0..<200 {
            if d.add(CGPoint(x: CGFloat(i) * 4, y: 300 + CGFloat(i % 3)), at: Double(i) * 0.01) { fired = true }
        }
        #expect(!fired)
    }

    @Test func tinyJitterIsNotAShake() {
        var d = ShakeDetector(sensitivity: 3)
        #expect(!feed(&d, swings: 20, amplitude: 6))
    }

    @Test func slowSwingsSpreadOverTimeAreNotAShake() {
        var d = ShakeDetector(sensitivity: 3)
        #expect(!feed(&d, swings: 6, amplitude: 120, steps: 10, dt: 0.06))
    }

    @Test func higherSensitivityNeedsLess() {
        var low = ShakeDetector(sensitivity: 1)
        var high = ShakeDetector(sensitivity: 5)
        #expect(!feed(&low, swings: 4, amplitude: 30))
        #expect(feed(&high, swings: 4, amplitude: 30))
    }

    @Test func resetsAfterFiring() {
        var d = ShakeDetector(sensitivity: 3)
        #expect(feed(&d, swings: 6, amplitude: 80))
        let firedAgain = d.add(CGPoint(x: 0, y: 0), at: 100)
        #expect(!firedAgain)
    }
}

@Suite struct ShelfPlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let size = CGSize(width: 240, height: 260)

    @Test func nearCursorSitsBesideCursor() {
        let f = ShelfPlacement.frame(size: size, cursor: CGPoint(x: 400, y: 500), visible: screen,
                                     mode: .nearCursor, occupied: [])
        #expect(f.minX > 400)
        #expect(f.contains(CGPoint(x: 400, y: 500)) == false)
        #expect(screen.contains(f))
    }

    @Test func clampsInsideScreenNearEdges() {
        let f = ShelfPlacement.frame(size: size, cursor: CGPoint(x: 1435, y: 870), visible: screen,
                                     mode: .nearCursor, occupied: [])
        #expect(screen.contains(f))
        #expect(f.maxX < 1435)   // lật sang trái con trỏ khi bên phải hết chỗ
    }

    @Test func rightEdgeDocksAtRight() {
        let f = ShelfPlacement.frame(size: size, cursor: .zero, visible: screen, mode: .rightEdge, occupied: [])
        #expect(abs(f.maxX - (screen.maxX - ShelfPlacement.margin)) < 0.5)
        #expect(screen.contains(f))
    }

    @Test func cascadesAwayFromExistingShelf() {
        let first = ShelfPlacement.frame(size: size, cursor: .zero, visible: screen, mode: .rightEdge, occupied: [])
        let second = ShelfPlacement.frame(size: size, cursor: .zero, visible: screen, mode: .rightEdge,
                                          occupied: [first])
        #expect(first.origin != second.origin)
        #expect(screen.contains(second))
    }
}

@Suite struct FileNamingTests {
    @Test func uniqueURLAddsCounter() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = FileNaming.uniqueURL(in: dir, name: "note", ext: "txt")
        #expect(a.lastPathComponent == "note.txt")
        try Data().write(to: a)
        let b = FileNaming.uniqueURL(in: dir, name: "note", ext: "txt")
        #expect(b.lastPathComponent == "note 2.txt")
    }

    @Test func sanitizesSlashesAndEmpty() {
        #expect(FileNaming.sanitize("a/b:c") == "a-b-c")
        #expect(FileNaming.sanitize("   ") == "Untitled")
    }

    @Test func summaryText() {
        #expect(FileNaming.summary(count: 1, bytes: nil) == "1 item")
        #expect(FileNaming.summary(count: 4, bytes: 12_400_000).hasPrefix("4 items · "))
    }

    @Test func shelfNameFromCommonFolder() {
        let urls = ["/Users/a/Desktop/Shots/1.png", "/Users/a/Desktop/Shots/2.png"].map { URL(fileURLWithPath: $0) }
        #expect(FileNaming.suggestedShelfName(for: urls) == "Shots")
        let mixed = ["/a/x/1.png", "/b/y/2.pdf"].map { URL(fileURLWithPath: $0) }
        #expect(FileNaming.suggestedShelfName(for: mixed) == nil)
    }
}
