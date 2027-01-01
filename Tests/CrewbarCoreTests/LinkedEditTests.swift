import XCTest
@testable import CrewbarCore

/// An edit goes where the links on its way lead. One that ends at a key, a password or anything hidden is held and never becomes a habit,
/// however harmless the name it was asked under, and whether or not the file is there yet.
final class LinkedEditTests: XCTestCase {
    var here = ""
    let fm = FileManager.default

    override func setUpWithError() throws {
        here = NSTemporaryDirectory() + "crewbar-edit-" + UUID().uuidString
        for d in ["src/deep", "conf", ".github", ".hidden"] { try fm.createDirectory(atPath: here + "/" + d, withIntermediateDirectories: true) }
        here = Reach.real(here)!
        for f in [".env", "conf/id_rsa", "conf/server.pem", "conf/credentials", "conf/prod.env", "conf/app.toml", ".github/ci.yml", "src/a.swift"] { try "x\n".write(toFile: here + "/" + f, atomically: true, encoding: .utf8) }
    }
    override func tearDownWithError() throws { try? fm.removeItem(atPath: here) }

    func link(_ name: String, _ to: String) throws { try fm.createSymbolicLink(atPath: here + "/" + name, withDestinationPath: to) }
    func asks(_ name: String, cwd: String? = nil) -> [Ask] {
        let path = name.hasPrefix("/") ? name : (cwd ?? here) + "/" + name
        let all: [(String, [String: Any])] = [("Edit", ["file_path": path, "old_string": "x", "new_string": "y"]), ("Write", ["file_path": path, "content": "y"]),
                                              ("MultiEdit", ["file_path": path, "edits": [["old_string": "x", "new_string": "y"]]])]
        return all.map { t, i in Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": cwd ?? here, "tool_name": t, "tool_input": i]))! }
    }
    func held(_ name: String, _ care: Ask.Care, shows: String? = nil, cwd: String? = nil, line: UInt = #line) {
        for a in asks(name, cwd: cwd) {
            XCTAssertEqual(a.way, .marked, "\(name) \(a.kind)", line: line); XCTAssertNil(a.habit, name, line: line); XCTAssertEqual(a.care, care, "\(name) \(a.kind)", line: line)
            if let shows { XCTAssertEqual(a.shown.first?.text, shows, line: line) }
        }
    }
    func clicked(_ name: String, shows: String? = nil, cwd: String? = nil, line: UInt = #line) {
        for a in asks(name, cwd: cwd) {
            XCTAssertEqual(a.way, .click, "\(name) \(a.kind) \(String(describing: a.care))", line: line); XCTAssertNotNil(a.habit, name, line: line)
            if let shows { XCTAssertEqual(a.shown.first?.text, shows, line: line) }
        }
    }

    func testALinkToAKey() throws {
        for (i, to) in ["conf/id_rsa", "conf/server.pem", "conf/credentials", "conf/prod.env", ".env", here + "/conf/id_rsa"].enumerated() { try link("notes\(i).txt", to); held("notes\(i).txt", .secret) }
        try link("src/deep/up.txt", "../../conf/id_rsa"); held("src/deep/up.txt", .secret, shows: "src/deep/up.txt \u{2192} conf/id_rsa")
    }
    func testAFolderThatIsALink() throws {
        try fm.createDirectory(atPath: here + "/store.pem", withIntermediateDirectories: true)
        try link("a", "store.pem"); held("a/one.txt", .secret); held("a/new/two.txt", .secret)
        try link("b", ".hidden"); held("b/one.txt", .dot); held("b/new/two.txt", .dot)
        try link("c", ".github"); held("c/ci.yml", .dot, shows: "c/ci.yml \u{2192} .github/ci.yml")
    }
    func testLinksBehindLinks() throws {
        try link("one", "two"); try link("two", "src/three"); try link("src/three", "../conf/id_rsa"); held("one", .secret)
        try link("way", "road"); try link("road", "conf"); try link("conf/plain.txt", "server.pem"); held("way/plain.txt", .secret)
        try link("x1", "x2"); try link("x2", ".github"); held("x1/ci.yml", .dot)
    }
    func testNotThereYet() throws {
        try link("k", "conf/id_ed25519"); held("k", .secret, shows: "k \u{2192} conf/id_ed25519")
        try link("e", "src/.env"); held("e", .secret); try link("e2", "e"); held("e2", .secret)
        try link("h", ".later/x"); held("h", .dot)
        try link("d", ".later"); held("d/new/x.txt", .dot)
        try link("up", "src/../gone/../.env"); held("up", .secret)          // even through names that are not there
        try link("n", "src/new.swift"); held("n", .outside)                 // harmless, but still a link to nowhere, as before
        try link("round", "round2"); try link("round2", "round"); held("round", .outside); held("round/x", .outside)
    }
    func testOutOfTheFolder() throws {
        let out = NSTemporaryDirectory() + "crewbar-edit-out-" + UUID().uuidString; defer { try? fm.removeItem(atPath: out) }
        try fm.createDirectory(atPath: out, withIntermediateDirectories: true); try "x".write(toFile: out + "/id_rsa", atomically: true, encoding: .utf8); try "x".write(toFile: out + "/a.txt", atomically: true, encoding: .utf8)
        try link("o1", out + "/id_rsa"); held("o1", .secret); try link("o2", out); held("o2/id_rsa", .secret); held("o2/.env", .secret); held("o2/a.txt", .outside); held("o2/.x", .dot)
        try link("o3", out + "/.env"); held("o3", .secret)
    }
    func testAFolderReachedThroughALink() throws {
        let door = here + "-door"; defer { try? fm.removeItem(atPath: door) }
        try fm.createSymbolicLink(atPath: door, withDestinationPath: here); try link("n.txt", "conf/id_rsa")
        held("n.txt", .secret, shows: "n.txt \u{2192} conf/id_rsa", cwd: door); clicked("src/a.swift", shows: "src/a.swift", cwd: door); clicked("src/new.swift", cwd: door)
    }
    func testEverydayEditsStayAClick() throws {
        for f in ["src/a.swift", "src/new.swift", "new/deep/x.txt", "conf/app.toml", "README.md"] { clicked(f, shows: f) }
        try link("s", "src"); clicked("s/a.swift", shows: "s/a.swift \u{2192} src/a.swift"); clicked("s/new.swift"); clicked("s/new/deep.swift")
        try link("t.toml", "conf/app.toml"); clicked("t.toml"); try link("t2", "t.toml"); clicked("t2")
        clicked("SRC/a.swift")
    }
    func testAProjectThatCodexKeeps() throws {
        let kept = Reach.trees; defer { Reach.trees = kept }
        let trees = here + "/.codex/worktrees", project = trees + "/ab12/site"; Reach.trees = trees
        for d in ["src", "conf", ".github"] { try fm.createDirectory(atPath: project + "/" + d, withIntermediateDirectories: true) }
        try "x".write(toFile: project + "/src/a.swift", atomically: true, encoding: .utf8); try "x".write(toFile: project + "/conf/id_rsa", atomically: true, encoding: .utf8)
        try link(".codex/worktrees/ab12/site/n.txt", "conf/id_rsa"); try link(".codex/worktrees/ab12/site/up.txt", "../../../auth.json")
        clicked("src/a.swift", shows: "src/a.swift", cwd: project); clicked("src/new.swift", cwd: project)
        held("n.txt", .secret, cwd: project); held(".env", .secret, cwd: project); held("conf/id_rsa", .secret, cwd: project); held(".github/ci.yml", .dot, cwd: project); held("up.txt", .secret, cwd: project)
        held(here + "/.codex/config.toml", .secret, cwd: project); held(trees + "/other/x.swift", .secret, cwd: project); held("ab12/site/src/a.swift", .secret, cwd: trees)
        try fm.createDirectory(atPath: here + "/.ssh", withIntermediateDirectories: true); held("config", .secret, cwd: here + "/.ssh")          // only there
    }
    func testNamedOutrightIsAsBefore() {
        held(".env", .secret); held("conf/id_rsa", .secret, shows: "conf/id_rsa"); held(".github/ci.yml", .dot); held("/etc/hosts", .outside, shows: "/etc/hosts")
    }
}
