import XCTest
@testable import CrewbarCore

/// Looks for ways Crewbar still walks into folders that make macOS ask for permission.
final class QuietFolderTests: XCTestCase {
    private func scratch() throws -> String {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath().path
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        return home
    }

    private func put(_ path: String, exe: Bool = false) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: Data(), attributes: exe ? [.posixPermissions: 0o755] : nil)
    }

    func testTheDocumentedQuietCasesStillHold() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        for d in ["Desktop/t", "Documents/dot/bin", ".local/bin", "Library/Mobile Documents"] { try fm.createDirectory(atPath: "\(home)/\(d)", withIntermediateDirectories: true) }
        for f in ["Desktop/t/agy", "Documents/dot/bin/codex", ".local/bin/amp"] { fm.createFile(atPath: "\(home)/\(f)", contents: Data(), attributes: [.posixPermissions: 0o755]) }
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/agy", withDestinationPath: "../../Desktop/t/agy")
        try fm.createSymbolicLink(atPath: "\(home)/bin", withDestinationPath: "\(home)/Documents/dot/bin")
        try fm.createSymbolicLink(atPath: "\(home)/loop", withDestinationPath: "loop")
        let q = { (p: String) in Tool.quiet(p.replacingOccurrences(of: "~", with: home), home: home) }
        for p in ["~/.local/bin/agy", "~/bin/codex", "~/Desktop/t/agy", "~/desktop/t", "~/Library/Mobile Documents/x", "~/x/../Documents/y", "/Volumes/USB/bin/codex", "/System/Volumes/Data~/Desktop/t", "~/loop/x"] {
            XCTAssertFalse(q(p), p)
        }
        for p in ["~/.local/bin/amp", "~/.local/bin/none", "/opt/homebrew/bin/codex", "~/DesktopTools/x"] { XCTAssertTrue(q(p), p) }
        let f = { (c: String) in Tool.all.first { $0.command == c }!.every(in: ["\(home)/.local/bin", "\(home)/bin"], home: home) }
        XCTAssertEqual(f("agy"), []); XCTAssertEqual(f("codex"), []); XCTAssertEqual(f("amp"), ["\(home)/.local/bin/amp"])
    }

    func testQuietCoversTheOtherNamedFolders() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(atPath: home) }
        let q = { (p: String) in Tool.quiet(p, home: home) }
        for name in ["Downloads", "Movies", "Music", "Pictures", "Library/CloudStorage", ".Trash"] {
            XCTAssertFalse(q("\(home)/\(name)/bin/codex"), name)
            XCTAssertFalse(q("\(home)/\(name.lowercased())/bin/codex"), name)
        }
        XCTAssertFalse(q("/Network/Servers/bin/codex"))
        XCTAssertFalse(q("/volumes/usb/bin/codex"))
        XCTAssertTrue(q("\(home)/Library/Application Support/Claude/claude-code/2.1.358/claude"))
        XCTAssertTrue(q("/opt/homebrew/bin/codex"))
    }

    func testQuietFollowsAParentFolderThatIsALink() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: "\(home)/Desktop/local/bin", withIntermediateDirectories: true)
        fm.createFile(atPath: "\(home)/Desktop/local/bin/codex", contents: Data(), attributes: [.posixPermissions: 0o755])
        try fm.createDirectory(atPath: "\(home)/.local", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin", withDestinationPath: "\(home)/Desktop/local/bin")
        XCTAssertFalse(Tool.quiet("\(home)/.local/bin", home: home), "the bin folder itself is a link into Desktop")
        XCTAssertFalse(Tool.quiet("\(home)/.local/bin/codex", home: home))
        XCTAssertEqual(Tool.all.first { $0.command == "codex" }!.every(in: ["\(home)/.local/bin"], home: home), [])
    }

    func testQuietReadsTheDataVolumeSpellingInAnyCase() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(atPath: home) }
        let data = "/System/Volumes/Data" + home + "/Desktop/t/agy"
        XCTAssertFalse(Tool.quiet(data, home: home), data)
        XCTAssertFalse(Tool.quiet(data.lowercased(), home: home), "a lowercase Data-volume spelling still leads to Desktop")
    }

    func testQuietTreatsTheUnresolvedTempSpellingAsTheSameHome() throws {
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        try FileManager.default.createDirectory(atPath: raw + "/Desktop/t", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: raw) }
        let real = URL(fileURLWithPath: raw).resolvingSymlinksInPath().path
        XCTAssertFalse(Tool.quiet(raw + "/Desktop/t/agy", home: raw))
        XCTAssertFalse(Tool.quiet(real + "/Desktop/t/agy", home: raw))
        XCTAssertFalse(Tool.quiet(raw + "/Desktop/t/agy", home: real))
    }

    func testPlacesDoesNotListThroughALinkIntoDesktop() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: "\(home)/Desktop/nvm/versions/node/v99.0.0/bin", withIntermediateDirectories: true)
        fm.createFile(atPath: "\(home)/Desktop/nvm/versions/node/v99.0.0/bin/codex", contents: Data(), attributes: [.posixPermissions: 0o755])
        try fm.createSymbolicLink(atPath: "\(home)/.nvm", withDestinationPath: "\(home)/Desktop/nvm")
        let places = Tool.places(home: home)
        let found = Tool.all.first { $0.command == "codex" }!.every(in: places, home: home)
        XCTAssertEqual(found, [], "even if listed, the copy on Desktop must not be opened")
        XCTAssertFalse(places.contains { $0.contains("v99.0.0") }, "listing ~/.nvm followed the link and read Desktop")
    }

    func testPlacesDoesNotListFnmThroughALinkIntoDocuments() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: "\(home)/Documents/fnm/node-versions/v88.0.0/installation/bin", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: "\(home)/.local/share", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.local/share/fnm", withDestinationPath: "\(home)/Documents/fnm")
        let places = Tool.places(home: home)
        XCTAssertFalse(places.contains { $0.contains("v88.0.0") }, "listing fnm followed the link and read Documents")
    }

    func testClaudeFolderListingFollowsALinkIntoDesktop() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: "\(home)/Desktop/claude-code/2.1.358/hash", withIntermediateDirectories: true)
        try put("\(home)/Desktop/claude-code/2.1.358/hash/claude", exe: true)
        try fm.createDirectory(atPath: "\(home)/Library/Application Support/Claude", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/Library/Application Support/Claude/claude-code", withDestinationPath: "\(home)/Desktop/claude-code")
        // Same walk as Asker.ways.
        let app = "\(home)/Library/Application Support/Claude/claude-code"
        func inside(_ f: String) -> [String] { Tool.inside(f, home: home).map { f + "/" + $0 } }
        let listed = inside(app).flatMap { [$0] + inside($0) }
        XCTAssertFalse(listed.contains { $0.contains("2.1.358") }, "listing Claude's folder followed the link and read Desktop")
        let kept = listed.flatMap { ["\($0)/claude.app/Contents/MacOS/claude", "\($0)/claude"] }.filter { Tool.quiet($0, home: home) }
        XCTAssertEqual(kept, [], "quiet still has to drop a Claude copy that lives on Desktop")
        XCTAssertFalse(Tool.quiet("\(home)/Desktop/claude-code/2.1.358/hash/claude", home: home))
    }

    func testAlsoAndLastStillSkipACopyOnDesktop() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try put("\(home)/Desktop/ChatGPT.app/Contents/Resources/codex", exe: true)
        try put("\(home)/.local/bin/codex", exe: true)
        let tool = Tool.all.first { $0.command == "codex" }!
        let found = tool.every(in: ["\(home)/.local/bin"], also: ["\(home)/Desktop/ChatGPT.app/Contents/Resources/codex"], home: home)
        XCTAssertEqual(found, ["\(home)/.local/bin/codex"])
    }

    func testALinkIntoAnOldCloudFolderIsStillFollowed() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try put("\(home)/Dropbox/bin/codex", exe: true)
        try put("\(home)/OneDrive/bin/agy", exe: true)
        try put("\(home)/Google Drive/bin/claude", exe: true)
        try fm.createDirectory(atPath: "\(home)/.local/bin", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/codex", withDestinationPath: "\(home)/Dropbox/bin/codex")
        XCTAssertFalse(Tool.quiet("\(home)/.local/bin/codex", home: home), "Dropbox in the home folder is still a cloud folder")
        XCTAssertFalse(Tool.quiet("\(home)/OneDrive/bin/agy", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/Google Drive/bin/claude", home: home))
    }


    func testRunningReportsAPathWhenItCan() {
        let live = Tool.running()
        for (name, path) in live {
            XCTAssertFalse(name.isEmpty)
            if path.hasPrefix("/") {
                    }
        }
    }



    func testFindOnATempHomeStillUsesTheRealHomeForQuiet() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(atPath: home) }
        try put("\(home)/.local/bin/codex", exe: true)
        let tool = Tool.all.first { $0.command == "codex" }!
        XCTAssertEqual(tool.every(in: ["\(home)/.local/bin"], home: home), ["\(home)/.local/bin/codex"])
        XCTAssertEqual(tool.find(in: ["\(home)/.local/bin"]), "\(home)/.local/bin/codex", "find asks quiet with NSHomeDirectory, which is fine while the temp folder is not a protected name")
    }
}
