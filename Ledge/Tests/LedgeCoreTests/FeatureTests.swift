import CoreGraphics
import Foundation
import Testing
@testable import LedgeCore

@Suite struct KeyComboTests {
    @Test func displayUsesMacOrder() {
        let combo = KeyCombo(keyCode: 49, modifiers: [.command, .shift, .option, .control])
        #expect(combo.display == "⌃⌥⇧⌘Space")
    }

    @Test func carbonFlags() {
        #expect(KeyModifiers([.option, .shift]).carbon == 2048 | 512)
    }

    @Test func globalNeedsRealModifier() {
        #expect(!KeyCombo(keyCode: 0, modifiers: .shift).isValidGlobal)
        #expect(KeyCombo(keyCode: 0, modifiers: .control).isValidGlobal)
        #expect(KeyCombo(keyCode: 122, modifiers: []).isValidGlobal) // F1
    }

    @Test func codableRoundTrip() throws {
        let c = KeyCombo(keyCode: 9, modifiers: [.option, .shift])
        let back = try JSONDecoder().decode(KeyCombo.self, from: JSONEncoder().encode(c))
        #expect(back == c)
    }
}

@Suite struct BatchRenameTests {
    @Test func replaceKeepsExtension() {
        let r = BatchRename.replace(find: "IMG", with: "Trip", caseSensitive: false)
        #expect(r.newNames(for: ["img_01.JPG", "IMG_02.jpg"]) == ["Trip_01.JPG", "Trip_02.jpg"])
    }

    @Test func addPrefixSuffix() {
        #expect(BatchRename.add(text: "draft-", atStart: true).newName(for: "a.txt", index: 0) == "draft-a.txt")
        #expect(BatchRename.add(text: " v2", atStart: false).newName(for: "a.txt", index: 0) == "a v2.txt")
    }

    @Test func formatPadsNumbers() {
        let r = BatchRename.format(base: "Photo", start: 1, digits: 3, numberFirst: false)
        #expect(r.newNames(for: ["x.png", "y.png"]) == ["Photo 001.png", "Photo 002.png"])
    }

    @Test func findsProblems() {
        let p = BatchRename.problems(in: ["a.png", "A.png", "b/c.png", ".png"])
        #expect(p[0] == "duplicate" && p[1] == "duplicate")
        #expect(p[2] == "invalid")
        #expect(p[3] != nil)
    }
}

@Suite struct ShelfSnappingTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)

    @Test func snapsToRightEdge() {
        let f = CGRect(x: 1440 - 260 + 22 - 20, y: 300, width: 260, height: 300)
        let r = ShelfSnapping.snap(f, visible: screen, others: [])
        #expect(r.edge == .right)
        #expect(abs(r.frame.maxX - ShelfSnapping.inset - screen.maxX) < 0.5)
    }

    @Test func freeWhenFarFromEdges() {
        let f = CGRect(x: 500, y: 300, width: 260, height: 300)
        let r = ShelfSnapping.snap(f, visible: screen, others: [])
        #expect(r.edge == nil)
        #expect(r.frame == f)
    }

    @Test func alignsTopWithNeighbour() {
        let other = CGRect(x: 200, y: 400, width: 260, height: 300)
        let f = CGRect(x: 500, y: 410, width: 260, height: 290)
        let r = ShelfSnapping.snap(f, visible: screen, others: [other])
        #expect(r.frame.maxY == other.maxY)
    }

    @Test func retractLeavesPeek() {
        let f = CGRect(x: 1180, y: 300, width: 260, height: 300)
        let hidden = ShelfSnapping.retracted(f, edge: .right, visible: screen)
        #expect(abs((screen.maxX - (hidden.minX + ShelfSnapping.inset)) - ShelfSnapping.peek) < 0.5)
        let shown = ShelfSnapping.revealed(hidden, edge: .right, visible: screen)
        #expect(shown.maxX - ShelfSnapping.inset <= screen.maxX)
    }
}

@Suite struct LedgeCommandTests {
    @Test func parsesAdd() throws {
        let url = try #require(URL(string: "ledge://add?path=/tmp/a.png&path=~/b.txt&last=1"))
        guard case let .add(paths, _, _, last, _) = LedgeCommand(url: url) else {
            Issue.record("not add"); return
        }
        #expect(paths.first == "/tmp/a.png")
        #expect(paths.last?.hasSuffix("/b.txt") == true && paths.last?.hasPrefix("~") == false)
        #expect(last)
    }

    @Test func parsesSimpleCommands() throws {
        #expect(LedgeCommand(url: try #require(URL(string: "ledge://new"))) == .newShelf(name: nil))
        #expect(LedgeCommand(url: try #require(URL(string: "ledge://reopen"))) == .reopenLast)
        #expect(LedgeCommand(url: try #require(URL(string: "ledge://capture?mode=window"))) == .capture(.window))
        #expect(LedgeCommand(url: try #require(URL(string: "ledge://nope"))) == nil)
        #expect(LedgeCommand(url: try #require(URL(string: "ledge://add"))) == nil)
    }

    @Test func buildsAddURL() throws {
        let url = try #require(LedgeCommand.addURL(paths: ["/a b/c.png"]))
        #expect(LedgeCommand(url: url) == .add(paths: ["/a b/c.png"], texts: [], links: [], toLastShelf: false, name: nil))
    }
}

@Suite struct FolderRuleTests {
    @Test func topLevelOnlyByDefault() {
        let r = FolderRule(path: "/Users/x/Downloads")
        #expect(r.matches("/Users/x/Downloads/a.pdf"))
        #expect(!r.matches("/Users/x/Downloads/sub/a.pdf"))
        #expect(!r.matches("/Users/x/Downloads/.hidden"))
        #expect(!r.matches("/Users/x/Downloads/movie.mp4.crdownload"))
        #expect(!r.matches("/Users/x/Other/a.pdf"))
    }

    @Test func extensionsAndSubfolders() {
        var r = FolderRule(path: "/d", includeSubfolders: true, extensions: FolderRule.parseExtensions("PNG, .jpg"))
        #expect(r.matches("/d/sub/x.png"))
        #expect(r.matches("/d/x.JPG"))
        #expect(!r.matches("/d/x.pdf"))
        r.includeSubfolders = false
        #expect(!r.matches("/d/sub/x.png"))
    }
}
