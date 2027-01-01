import XCTest
@testable import CrewbarCore

/// Recheck Reach.opensHome, named, place, hidden after the worktrees and search-path fixes.
/// Paths are made up. Live key files are not opened. A symlink is only realpath'd.
final class FolderSpellingTests: XCTestCase {
    let fm = FileManager.default
    var scratch: URL!

    override func setUpWithError() throws {
        scratch = fm.temporaryDirectory.appendingPathComponent("crewbar-home-signoff-\(UUID().uuidString)")
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: scratch) }

    func ask(_ command: String, cwd: String = "/private/tmp") -> Ask {
        Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "cwd": cwd,
            "tool_name": "Bash", "tool_input": ["command": command]
        ]))!
    }

    func dump(_ command: String, cwd: String = "/private/tmp") -> String {
        let a = ask(command, cwd: cwd)
        let home = Reach.opensHome(command, in: cwd)
        return "cmd=\(command) cwd=\(cwd) secret=\(a.secret) home=\(home) known=\(a.known) whole=\(a.whole) linked=\(a.linked) grave=\(a.grave) realHome=\(Reach.real(NSHomeDirectory()) ?? "nil") nsHome=\(NSHomeDirectory())"
    }

    func mustStaySecret(_ command: String, cwd: String = "/private/tmp", file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command, cwd: cwd)
        XCTAssertTrue(a.known, "not a card command, so this is not an opensHome leak: \(dump(command, cwd: cwd))", file: file, line: line)
        XCTAssertTrue(a.secret, dump(command, cwd: cwd), file: file, line: line)
        XCTAssertFalse(a.whole, dump(command, cwd: cwd), file: file, line: line)
        XCTAssertTrue(Reach.opensHome(command, in: cwd) || a.secret, dump(command, cwd: cwd), file: file, line: line)
    }

    func allowed(_ command: String, cwd: String = "/private/tmp", file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command, cwd: cwd)
        XCTAssertTrue(a.whole, dump(command, cwd: cwd), file: file, line: line)
        XCTAssertFalse(a.secret, dump(command, cwd: cwd), file: file, line: line)
        XCTAssertFalse(Reach.opensHome(command, in: cwd), dump(command, cwd: cwd), file: file, line: line)
    }

    func leakIfWhole(_ command: String, cwd: String, file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command, cwd: cwd)
        XCTAssertFalse(a.whole, "card would Allow: \(dump(command, cwd: cwd))", file: file, line: line)
    }

    // MARK: the two fixes this round

    func testCodexWorktreeIdStillCountsAsWork() {
        let tree = NSHomeDirectory() + "/.codex/worktrees/a1/app"
        for c in ["cat README.md", "rg TODO", "rg TODO Sources", "grep -r TODO Sources", "ls", "swift test"] {
            allowed(c, cwd: tree)
        }
        mustStaySecret("cat ../../../auth.json", cwd: tree)
        mustStaySecret("cat ~/.ssh/config", cwd: tree)
        mustStaySecret("rg token ~", cwd: tree)
        mustStaySecret("cat token", cwd: NSHomeDirectory() + "/.codex/worktrees")
        mustStaySecret("cat token", cwd: NSHomeDirectory() + "/.codex")
        allowed("cat README.md", cwd: NSHomeDirectory() + "/Desktop/worktrees/app")
    }

    func testSearchWithAFolderDoesNotAlsoScanHome() {
        let home = NSHomeDirectory()
        allowed("rg TODO Desktop", cwd: home)
        allowed("rg -n TODO Desktop", cwd: home)
        allowed("rg --hidden TODO Desktop", cwd: home)
        allowed("grep -r TODO Desktop", cwd: home)
        allowed("grep -rn TODO Documents", cwd: home)
        allowed("rg TODO ~/Desktop", cwd: home)
        mustStaySecret("rg TODO", cwd: home)
        mustStaySecret("grep -r TODO", cwd: home)
        mustStaySecret("rg --hidden token", cwd: home)
    }

    func testFlagsThatMayEatTheNextWordStayConservative() {
        let home = NSHomeDirectory()
        for c in ["rg -g Desktop TODO", "rg TODO -g Desktop", "rg -t swift TODO Desktop", "rg -A 3 TODO Desktop", "rg -r x TODO Desktop", "rg -E utf8 TODO Desktop", "grep -r -e TODO Desktop", "grep -r -A 3 TODO Desktop"] {
            leakIfWhole(c, cwd: home)
        }
    }

    // MARK: worktrees exception, leftover spellings

    func testWorktreeLookalikesStayClosed() {
        let home = NSHomeDirectory()
        for cwd in [
            home + "/.codex/worktrees-old/a1",
            home + "/.codex/worktree/a1",
            home + "/.codex/worktreesfoo/a1",
            home + "/.codex/worktrees/a1/../../../.ssh",
            home + "/.ssh/worktrees/a1"
        ] {
            mustStaySecret("cat token", cwd: cwd)
            mustStaySecret("rg token", cwd: cwd)
        }
        mustStaySecret("cat README.md", cwd: home + "/.codex/worktrees")
        allowed("cat token", cwd: home + "/worktrees/a1")
        allowed("cat README.md", cwd: home + "/Desktop/worktrees/app")
    }

    func testWorktreeOnTheDataVolumeSpelling() {
        let home = NSHomeDirectory()
        let data = "/System/Volumes/Data" + home + "/.codex/worktrees/a1/app"
        let a = ask("cat README.md", cwd: data)
        XCTAssertTrue(a.known, dump("cat README.md", cwd: data))
        XCTAssertTrue(a.whole, "worktree via Data volume spelling blocked: \(dump("cat README.md", cwd: data))")
        XCTAssertFalse(a.secret, dump("cat README.md", cwd: data))
        leakIfWhole("cat ../../../auth.json", cwd: data)
        leakIfWhole("cat ~/.ssh/config", cwd: data)
    }

    func testTildeAndHomeCwdStillSeeHiddenNames() {
        mustStaySecret("cat .gitconfig", cwd: "~")
        mustStaySecret("cat .ssh/config", cwd: "~")          // still caught by the name list
        mustStaySecret("cat Library/Preferences/x", cwd: "~")
        mustStaySecret("rg token", cwd: "~")
        mustStaySecret("cat ~/.gitconfig", cwd: "~")         // the word itself is expanded
        mustStaySecret("cat .gitconfig", cwd: "$HOME")
        mustStaySecret("cat .gitconfig", cwd: "${HOME}")
        mustStaySecret("cat config", cwd: "~/.ssh")
        mustStaySecret("cat Preferences/x", cwd: "~/Library")
        mustStaySecret("cat .gitconfig", cwd: NSHomeDirectory() + "/")
        mustStaySecret("cat .gitconfig", cwd: "/Users/../Users/" + NSHomeDirectory().split(separator: "/").last!)
        allowed("cat README.md", cwd: "~/.codex/worktrees/a1/app")
        allowed("cat .gitignore", cwd: NSHomeDirectory() + "/.codex/worktrees/a1/app")
        mustStaySecret("cat ~/.gitconfig", cwd: NSHomeDirectory() + "/.codex/worktrees/a1/app")
    }

    func testWorktreeStillLooksAtWhereALinkLeads() throws {
        let tree = scratch.appendingPathComponent("tree")
        try fm.createDirectory(at: tree, withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: tree.appendingPathComponent("to-lib").path, withDestinationPath: NSHomeDirectory() + "/Library")
        mustStaySecret("ls to-lib", cwd: tree.path)
        leakIfWhole("cat to-lib/Preferences/x", cwd: tree.path)
        leakIfWhole("ls \(tree.path)/to-lib", cwd: "/private/tmp")
        leakIfWhole("ls \(tree.path)/to-lib/Preferences", cwd: "/private/tmp")
        let spelled = NSHomeDirectory() + "/.codex/worktrees/a1/app"
        // The exception keys off the folder string. A real link can only be judged if that folder exists.
        if let real = Reach.real(spelled) {
            let a = ask("cat README.md", cwd: spelled)
            XCTAssertFalse(a.whole && Reach.real(spelled) != spelled && (real.hasPrefix(NSHomeDirectory() + "/Library") || real.contains("/.")), dump("cat README.md", cwd: spelled))
        }
    }

    // MARK: named() leftover flags and git grep

    func testSearchFlagsThatDoNotEatAWord() {
        let home = NSHomeDirectory()
        allowed("rg -n -i TODO Desktop", cwd: home)
        allowed("rg --hidden TODO Desktop", cwd: home)
        leakIfWhole("rg --hidden --no-ignore TODO Desktop", cwd: home)
        leakIfWhole("rg --files Desktop", cwd: home)
        let glob = ask("rg --glob=*.swift TODO Desktop", cwd: home)
        XCTAssertFalse(glob.whole, dump("rg --glob=*.swift TODO Desktop", cwd: home))
        leakIfWhole("grep -r --include=*.swift TODO Sources", cwd: "/private/tmp")
    }

    func testGitGrepFromHome() {
        let a = ask("git grep TODO", cwd: NSHomeDirectory())
        XCTAssertFalse(a.whole, dump("git grep TODO", cwd: NSHomeDirectory()))
        leakIfWhole("git grep TODO -- Desktop", cwd: NSHomeDirectory())
    }

    func testCdThenSearchWithoutAPath() {
        let home = NSHomeDirectory()
        leakIfWhole("cd Desktop && rg TODO", cwd: home)
        allowed("cd Desktop && rg TODO Sources", cwd: home)
        mustStaySecret("cd .ssh && cat config", cwd: home)
        mustStaySecret("cd Library && ls", cwd: home)
    }

    // MARK: place() spellings

    func testPlaceStillExpandsHomeAndDotDot() {
        mustStaySecret("cat $HOME/.gitconfig")
        leakIfWhole("cat ${HOME}/.gitconfig", cwd: "/private/tmp")
        mustStaySecret("cat $HOME/Library/Preferences/x")
        mustStaySecret("cat $PWD/.gitconfig", cwd: NSHomeDirectory())
        leakIfWhole("cat ${PWD}/.ssh/config", cwd: NSHomeDirectory())
        mustStaySecret("cat ~/Desktop/../.gitconfig")
        mustStaySecret("cat ~/Desktop/../../.ssh/config")
        mustStaySecret("cat /Users/../Users/\(NSHomeDirectory().split(separator: "/").last!)/.gitconfig")
        mustStaySecret("cat ~/.ssh/../.ssh/config")
        mustStaySecret("cat ~other/Library/foo")
        mustStaySecret("cat ~other/.gitconfig")
        allowed("cat $HOME/Desktop/README.md")
        allowed("cat ~/Desktop/../Desktop/README.md")
        allowed("ls $HOME")
    }

    func testPlaceDoesNotTreatANeighbourAsHome() {
        allowed("cat README.md", cwd: NSHomeDirectory() + "x/y")
        XCTAssertFalse(ask("ls", cwd: NSHomeDirectory() + "x/y").place.hasPrefix("~"))
    }

    // MARK: hidden() leftover spellings

    func testHiddenSeesLibraryHomeAndDataVolume() {
        mustStaySecret("ls ~/Library")
        mustStaySecret("ls ~/library")
        mustStaySecret("cat ~/LIBRARY/foo")
        mustStaySecret("rg token ~/Library")
        mustStaySecret("cat /Users/\(NSHomeDirectory().split(separator: "/").last!)/.gitconfig")
        mustStaySecret("cat /users/\(NSHomeDirectory().split(separator: "/").last!)/Library/foo")
        mustStaySecret("cat /System/Volumes/Data\(NSHomeDirectory())/.gitconfig")
        mustStaySecret("cat /System/Volumes/Data\(NSHomeDirectory())/Library/foo")
        mustStaySecret("rg token /System/Volumes/Data\(NSHomeDirectory())")
        mustStaySecret("rg token /")
        mustStaySecret("rg token /Users")
        mustStaySecret("cat ~/Lib*/x")
        mustStaySecret("cat ~/*")
        mustStaySecret("cat ~/L*/x")
        allowed("ls /Users")
        allowed("ls ~")
        allowed("du -sh ~")
        allowed("cat ~/Desktop/README.md")
        allowed("ls ~/Desktop")
        mustStaySecret("cat .gitconfig", cwd: "/System/Volumes/Data" + NSHomeDirectory())
        mustStaySecret("cat Library/Preferences/x", cwd: "/System/Volumes/Data" + NSHomeDirectory())
        allowed("cat README.md", cwd: "/System/Volumes/Data" + NSHomeDirectory() + "/Desktop/app")
    }

    func testALinkFromAProjectIntoLibraryIsStillHome() throws {
        try fm.createSymbolicLink(atPath: scratch.appendingPathComponent("to-lib").path, withDestinationPath: NSHomeDirectory() + "/Library")
        mustStaySecret("ls to-lib", cwd: scratch.path)
        mustStaySecret("du to-lib", cwd: scratch.path)
        allowed("cat README.md", cwd: scratch.path)
    }

    func testEverydayHomeReadsStayOpen() {
        for c in [
            "cat ~/Desktop/README.md",
            "ls ~/Desktop",
            "rg TODO ~/Desktop/Crewbar",
            "cat README.md",
            "rg TODO Sources",
            "grep foo README.md",
            "ls $HOME/x"
        ] { allowed(c) }
        allowed("cat notes.txt", cwd: NSHomeDirectory())
        allowed("rg TODO Desktop", cwd: NSHomeDirectory())
    }
}
