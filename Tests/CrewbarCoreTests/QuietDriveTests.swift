import AppKit
import XCTest
@testable import CrewbarCore

/// Last look at quiet folders after listing, Data-volume case, home cloud folders, and Desktop apps.
final class QuietDriveTests: XCTestCase {
    private func scratch() throws -> String {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath().path
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        return home
    }

    private func put(_ path: String, exe: Bool = false) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: Data(), attributes: exe ? [.posixPermissions: 0o755] : nil)
    }

    func testClaimedFixesStillHold() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: "\(home)/Desktop/nvm/versions/node/v99.0.0/bin", withIntermediateDirectories: true)
        try put("\(home)/Desktop/nvm/versions/node/v99.0.0/bin/codex", exe: true)
        try fm.createSymbolicLink(atPath: "\(home)/.nvm", withDestinationPath: "\(home)/Desktop/nvm")
        try fm.createDirectory(atPath: "\(home)/Documents/fnm/node-versions/v88.0.0/installation/bin", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: "\(home)/.local/share", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.local/share/fnm", withDestinationPath: "\(home)/Documents/fnm")
        try fm.createDirectory(atPath: "\(home)/Desktop/claude-code/2.1.358/hash", withIntermediateDirectories: true)
        try put("\(home)/Desktop/claude-code/2.1.358/hash/claude", exe: true)
        try fm.createDirectory(atPath: "\(home)/Library/Application Support/Claude", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/Library/Application Support/Claude/claude-code", withDestinationPath: "\(home)/Desktop/claude-code")
        try put("\(home)/Dropbox/bin/codex", exe: true)
        try put("\(home)/OneDrive/bin/agy", exe: true)
        try put("\(home)/Google Drive/bin/claude", exe: true)

        let places = Tool.places(home: home)
        XCTAssertFalse(places.contains { $0.contains("v99.0.0") }, "nvm listing still walked Desktop: \(places)")
        XCTAssertFalse(places.contains { $0.contains("v88.0.0") }, "fnm listing still walked Documents: \(places)")
        XCTAssertEqual(Tool.inside("\(home)/Library/Application Support/Claude/claude-code", home: home), [])
        XCTAssertFalse(Tool.quiet("/System/Volumes/Data\(home)/Desktop/t", home: home))
        XCTAssertFalse(Tool.quiet("/system/volumes/data\(home)/Desktop/t".lowercased(), home: home))
        XCTAssertFalse(Tool.quiet("\(home)/Dropbox/bin/codex", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/OneDrive/bin/agy", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/Google Drive/bin/claude", home: home))
        XCTAssertEqual(Tool.inside("\(home)/Desktop", home: home), [])
        XCTAssertEqual(Tool.inside("\(home)/Documents", home: home), [])
        XCTAssertEqual(Tool.inside("\(home)/Dropbox", home: home), [])
    }

    func testDataVolumeMixedCaseAndRealHome() {
        let home = NSHomeDirectory()
        let desk = home + "/Desktop"
        let data = "/System/Volumes/Data" + desk
        XCTAssertFalse(Tool.quiet(desk, home: home), desk)
        XCTAssertFalse(Tool.quiet(data, home: home), data)
        XCTAssertFalse(Tool.quiet(data.lowercased(), home: home), data.lowercased())
        XCTAssertFalse(Tool.quiet("/SYSTEM/VOLUMES/DATA\(desk)", home: home))
        XCTAssertFalse(Tool.quiet("/System/volumes/Data\(home)/Documents", home: home))
        XCTAssertFalse(Tool.quiet("/system/volumes/data\(home)/Downloads", home: home))
    }

    func testLinkTargetWrittenAsDataVolumeDesktop() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try put("\(home)/Desktop/t/codex", exe: true)
        try fm.createDirectory(atPath: "\(home)/.local/bin", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/codex", withDestinationPath: "/System/Volumes/Data\(home)/Desktop/t/codex")
        XCTAssertFalse(Tool.quiet("\(home)/.local/bin/codex", home: home), "link target uses the Data-volume spelling of Desktop")
        XCTAssertEqual(Tool.all.first { $0.command == "codex" }!.every(in: ["\(home)/.local/bin"], home: home), [])
    }

    func testNvmVersionsFolderItselfCanBeTheLink() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: "\(home)/Desktop/node/v77.0.0/bin", withIntermediateDirectories: true)
        try put("\(home)/Desktop/node/v77.0.0/bin/codex", exe: true)
        try fm.createDirectory(atPath: "\(home)/.nvm/versions", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.nvm/versions/node", withDestinationPath: "\(home)/Desktop/node")
        let places = Tool.places(home: home)
        XCTAssertFalse(places.contains { $0.contains("v77.0.0") }, "listing versions/node followed Desktop: \(places)")
        XCTAssertEqual(Tool.inside("\(home)/.nvm/versions/node", home: home), [])
    }

    func testFnmApplicationSupportLinkIntoDocuments() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: "\(home)/Documents/fnm-app/node-versions/v66.0.0/installation/bin", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: "\(home)/Library/Application Support", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/Library/Application Support/fnm", withDestinationPath: "\(home)/Documents/fnm-app")
        let places = Tool.places(home: home)
        XCTAssertFalse(places.contains { $0.contains("v66.0.0") }, "listing Application Support fnm followed Documents: \(places)")
    }

    func testClaudeHashFolderLinkIntoDesktop() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: "\(home)/Desktop/hash/claude.app/Contents/MacOS", withIntermediateDirectories: true)
        try put("\(home)/Desktop/hash/claude.app/Contents/MacOS/claude", exe: true)
        try fm.createDirectory(atPath: "\(home)/Library/Application Support/Claude/claude-code/2.1.358", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/Library/Application Support/Claude/claude-code/2.1.358/2e91923ba1d1", withDestinationPath: "\(home)/Desktop/hash")
        let app = "\(home)/Library/Application Support/Claude/claude-code"
        func inside(_ f: String) -> [String] { Tool.inside(f, home: home).map { f + "/" + $0 } }
        let listed = inside(app).flatMap { [$0] + inside($0) }
        XCTAssertTrue(listed.contains { $0.hasSuffix("/2.1.358") }, "the version folder itself is not on Desktop")
        let hash = "\(home)/Library/Application Support/Claude/claude-code/2.1.358/2e91923ba1d1"
        XCTAssertFalse(Tool.quiet(hash, home: home), "the hash folder is a link into Desktop")
        XCTAssertEqual(Tool.inside(hash, home: home), [], "listing the hash folder followed Desktop")
        let kept = listed.flatMap { ["\($0)/claude.app/Contents/MacOS/claude", "\($0)/claude"] }.filter { path in
            var d: ObjCBool = false
            return Tool.quiet(path, home: home) && FileManager.default.fileExists(atPath: path, isDirectory: &d) && !d.boolValue
        }
        XCTAssertEqual(kept, [], "Asker must not keep a Claude copy that lives on Desktop")
        XCTAssertFalse(Tool.quiet(hash + "/claude.app/Contents/MacOS/claude", home: home))
    }

    func testHomeCloudFolderCaseAndLinks() throws {
        let fm = FileManager.default, home = try scratch(); defer { try? fm.removeItem(atPath: home) }
        try put("\(home)/Dropbox/bin/codex", exe: true)
        try put("\(home)/OneDrive/bin/agy", exe: true)
        try put("\(home)/Google Drive/bin/claude", exe: true)
        try fm.createDirectory(atPath: "\(home)/.local/bin", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/agy", withDestinationPath: "\(home)/OneDrive/bin/agy")
        try fm.createSymbolicLink(atPath: "\(home)/bin", withDestinationPath: "\(home)/Google Drive/bin")
        XCTAssertFalse(Tool.quiet("\(home)/dropbox/bin/codex", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/onedrive/bin/agy", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/google drive/bin/claude", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/.local/bin/agy", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/bin/claude", home: home))
        XCTAssertFalse(Tool.quiet("/System/Volumes/Data\(home)/Dropbox/bin/codex", home: home))
        XCTAssertEqual(Tool.all.first { $0.command == "agy" }!.every(in: ["\(home)/.local/bin"], home: home), [])
        XCTAssertEqual(Tool.all.first { $0.command == "claude" }!.every(in: ["\(home)/bin"], home: home), [])
    }

    func testNamedOneDriveAndDropboxVariants() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(atPath: home) }
        try put("\(home)/OneDrive - Personal/bin/codex", exe: true)
        try put("\(home)/Dropbox (Personal)/bin/agy", exe: true)
        try put("\(home)/GoogleDrive/bin/claude", exe: true)
        try FileManager.default.createDirectory(atPath: "\(home)/.local/bin", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: "\(home)/.local/bin/codex", withDestinationPath: "\(home)/OneDrive - Personal/bin/codex")
        try FileManager.default.createSymbolicLink(atPath: "\(home)/.local/bin/agy", withDestinationPath: "\(home)/Dropbox (Personal)/bin/agy")
        let one = Tool.quiet("\(home)/OneDrive - Personal/bin/codex", home: home)
        let drop = Tool.quiet("\(home)/Dropbox (Personal)/bin/agy", home: home)
        let goog = Tool.quiet("\(home)/GoogleDrive/bin/claude", home: home)
        let foundCodex = Tool.all.first { $0.command == "codex" }!.every(in: ["\(home)/.local/bin"], home: home)
        let foundAgy = Tool.all.first { $0.command == "agy" }!.every(in: ["\(home)/.local/bin"], home: home)
        XCTAssertFalse(one, "OneDrive - Personal is still a home cloud folder")
        XCTAssertEqual(foundCodex, [], "every() opened a copy under OneDrive - Personal")
        XCTAssertFalse(drop, "Dropbox (Personal) is still a home cloud folder")
        XCTAssertEqual(foundAgy, [], "every() opened a copy under Dropbox (Personal)")
    }


    func testCloudStorageAndICloudStillBlocked() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(atPath: home) }
        XCTAssertFalse(Tool.quiet("\(home)/Library/CloudStorage/Dropbox/bin/codex", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/Library/CloudStorage/GoogleDrive-x/bin/codex", home: home))
        XCTAssertFalse(Tool.quiet("\(home)/Library/Mobile Documents/com~apple~CloudDocs/bin/codex", home: home))
        XCTAssertEqual(Tool.inside("\(home)/Library/CloudStorage", home: home), [])
        XCTAssertEqual(Tool.inside("\(home)/Library/Mobile Documents", home: home), [])
    }

    func testUnresolvedVarSpellingStillFollowsIntoDesktop() throws {
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        try FileManager.default.createDirectory(atPath: raw + "/Desktop/t", withIntermediateDirectories: true)
        try put(raw + "/Desktop/t/codex", exe: true)
        try FileManager.default.createDirectory(atPath: raw + "/.local/bin", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: raw + "/.local/bin/codex", withDestinationPath: raw + "/Desktop/t/codex")
        defer { try? FileManager.default.removeItem(atPath: raw) }
        XCTAssertFalse(Tool.quiet(raw + "/.local/bin/codex", home: raw))
        XCTAssertFalse(Tool.quiet(raw + "/Desktop/t/codex", home: raw))
    }

    func testPlacesStillFindsAQuietNvmCopy() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(atPath: home) }
        try put("\(home)/.nvm/versions/node/v24.2.0/bin/codex", exe: true)
        try put("\(home)/.nvm/versions/node/v9.1.0/bin/codex", exe: true)
        let places = Tool.places(home: home)
        XCTAssertTrue(places.contains { $0.contains("v24.2.0") }, "\(places)")
        XCTAssertEqual(Tool.all.first { $0.command == "codex" }!.every(in: places, home: home).first, "\(home)/.nvm/versions/node/v24.2.0/bin/codex")
    }


}
