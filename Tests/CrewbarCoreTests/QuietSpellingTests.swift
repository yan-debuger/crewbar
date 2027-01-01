import AppKit
import XCTest
@testable import CrewbarCore

/// Last look: home cloud prefixes, Data-volume spelling, and whether Desktop apps stay unread.
final class QuietSpellingTests: XCTestCase {
    private func scratch() throws -> String {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath().path
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        return home
    }

    private func put(_ path: String, exe: Bool = false) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: Data(), attributes: exe ? [.posixPermissions: 0o755] : nil)
    }

    func testClaimedCloudPrefixesOnAScratchHome() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        let folders = [
            "Dropbox", "Dropbox (Personal)", "dropbox",
            "OneDrive", "OneDrive - Personal", "onedrive",
            "Google Drive", "Google Drive File Stream", "GoogleDrive", "googledrive",
            "iCloud Drive", "iCloudDrive", "iCloud"
        ]
        for name in folders {
            try put("\(home)/\(name)/bin/codex", exe: true)
            XCTAssertFalse(Tool.quiet("\(home)/\(name)/bin/codex", home: home), name)
            XCTAssertEqual(Tool.inside("\(home)/\(name)", home: home), [], name)
        }
        try fm.createDirectory(atPath: "\(home)/.local/bin", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/codex", withDestinationPath: "\(home)/OneDrive - Personal/bin/codex")
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/agy", withDestinationPath: "\(home)/Dropbox (Personal)/bin/codex")
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/claude", withDestinationPath: "\(home)/GoogleDrive/bin/codex")
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/amp", withDestinationPath: "\(home)/iCloud Drive/bin/codex")
        XCTAssertEqual(Tool.all.first { $0.command == "codex" }!.every(in: ["\(home)/.local/bin"], home: home), [])
        XCTAssertEqual(Tool.all.first { $0.command == "agy" }!.every(in: ["\(home)/.local/bin"], home: home), [])
        XCTAssertEqual(Tool.all.first { $0.command == "claude" }!.every(in: ["\(home)/.local/bin"], home: home), [])
        XCTAssertEqual(Tool.all.first { $0.command == "amp" }!.every(in: ["\(home)/.local/bin"], home: home), [])
        XCTAssertTrue(Tool.quiet("\(home)/DesktopTools/x", home: home))
        XCTAssertTrue(Tool.quiet("\(home)/.local/bin/none", home: home))
        XCTAssertTrue(Tool.quiet("\(home)/Projects/DropboxNotes", home: home), "prefix is only for a folder sitting in home")
    }

    func testDataVolumeAndLetterCaseForCloudFolders() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try put("\(home)/Dropbox/bin/codex", exe: true)
        try put("\(home)/OneDrive - Personal/bin/agy", exe: true)
        let real = ClaudeLog.real(URL(fileURLWithPath: home)).path
        let dataHome = "/System/Volumes/Data\(home)/Dropbox/bin/codex"
        let dataReal = "/System/Volumes/Data\(real)/Dropbox/bin/codex"
        let dataOne = "/System/Volumes/Data\(home)/OneDrive - Personal/bin/agy"
        let lowerData = "/system/volumes/data\(home)/Dropbox/bin/codex".lowercased()
        let mixedHome = home.replacingOccurrences(of: "/private/", with: "/Private/")
        XCTAssertFalse(Tool.quiet(dataHome, home: home), "Data-volume spelling of scratch Dropbox: home=\(home) real=\(real)")
        XCTAssertFalse(Tool.quiet(dataOne, home: home), "Data-volume spelling of OneDrive - Personal")
        XCTAssertFalse(Tool.quiet(lowerData, home: home), "lowercase Data-volume spelling of Dropbox")
    }



    func testQuietStillFindsAHomebrewCopy() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(atPath: home) }
        try put("\(home)/.local/bin/codex", exe: true)
        XCTAssertEqual(Tool.all.first { $0.command == "codex" }!.every(in: ["\(home)/.local/bin"], home: home), ["\(home)/.local/bin/codex"])
        XCTAssertTrue(Tool.quiet("/opt/homebrew/bin/codex", home: home))
    }

    func testEveryFollowsALowercasedCloudLinkOnScratch() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try put("\(home)/Dropbox/bin/codex", exe: true)
        try fm.createDirectory(atPath: "\(home)/.local/bin", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/codex", withDestinationPath: "\(home.lowercased())/Dropbox/bin/codex")
        let q = Tool.quiet("\(home)/.local/bin/codex", home: home)
        let found = Tool.all.first { $0.command == "codex" }!.every(in: ["\(home)/.local/bin"], home: home)
        XCTAssertFalse(q, "a link whose target spells home in lowercase still leads into Dropbox")
        XCTAssertEqual(found, [], "every() opened a copy under Dropbox through a lowercase home spelling")
    }
}
