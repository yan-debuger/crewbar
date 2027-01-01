import XCTest
@testable import CrewbarCore

/// Recheck Reach.opensHome after the card folder is spelled out and Data-volume paths are folded.
/// Paths are made up. Live key files are not opened. A symlink is only realpath'd.
final class BareCommandTests: XCTestCase {
    let fm = FileManager.default
    var scratch: URL!

    override func setUpWithError() throws {
        scratch = fm.temporaryDirectory.appendingPathComponent("crewbar-folder-signoff-\(UUID().uuidString)")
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
        return "cmd=\(command) cwd=\(cwd) secret=\(a.secret) home=\(home) known=\(a.known) whole=\(a.whole) linked=\(a.linked) grave=\(a.grave) place=\(a.place) realHome=\(Reach.real(NSHomeDirectory()) ?? "nil") nsHome=\(NSHomeDirectory()) dataHome=\(Reach.real("/System/Volumes/Data" + NSHomeDirectory()) ?? "nil")"
    }

    func mustStaySecret(_ command: String, cwd: String = "/private/tmp", file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command, cwd: cwd)
        XCTAssertTrue(a.known, "not a card command, so this is not an opensHome leak: \(dump(command, cwd: cwd))", file: file, line: line)
        XCTAssertTrue(a.secret, dump(command, cwd: cwd), file: file, line: line)
        XCTAssertFalse(a.whole, dump(command, cwd: cwd), file: file, line: line)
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

    // MARK: last round's two holes, now supposed to be closed

    func testLastRoundCwdSpellingsStayClosed() {
        let home = NSHomeDirectory()
        let user = home.split(separator: "/").last!
        mustStaySecret("cat .gitconfig", cwd: "~")
        mustStaySecret("cat .gitconfig", cwd: "$HOME")
        mustStaySecret("cat .gitconfig", cwd: "${HOME}")
        mustStaySecret("cat config", cwd: "~/.ssh")
        mustStaySecret("cat Preferences/x", cwd: "~/Library")
        mustStaySecret("cat .gitconfig", cwd: home + "/")
        mustStaySecret("cat .gitconfig", cwd: "/Users/../Users/\(user)")
        mustStaySecret("cat .gitconfig", cwd: "/System/Volumes/Data" + home)
        mustStaySecret("cat Library/Preferences/x", cwd: "/System/Volumes/Data" + home)
        allowed("cat README.md", cwd: "~/.codex/worktrees/a1/app")
        allowed("cat README.md", cwd: "/System/Volumes/Data" + home + "/.codex/worktrees/a1/app")
        allowed("cat README.md", cwd: "$HOME/.codex/worktrees/a1/app")
        leakIfWhole("cat ../../../auth.json", cwd: "/System/Volumes/Data" + home + "/.codex/worktrees/a1/app")
        leakIfWhole("cat ~/.ssh/config", cwd: "/System/Volumes/Data" + home + "/.codex/worktrees/a1/app")
    }

    func testMoreCwdSpellingsOfTheSamePlaces() {
        let home = NSHomeDirectory()
        let user = String(home.split(separator: "/").last!)
        for cwd in [
            "~/.ssh/",
            "~/.ssh/.",
            "$HOME/.ssh",
            "${HOME}/.ssh",
            home + "/.ssh",
            home + "/.ssh/",
            "/System/Volumes/Data" + home + "/.ssh",
            "/Users/../Users/\(user)/.ssh",
            "~/Library/",
            "$HOME/Library",
            "/System/Volumes/Data" + home + "/Library",
            "~/.codex",
            home + "/.codex/"
        ] {
            mustStaySecret("cat token", cwd: cwd)
            mustStaySecret("cat config", cwd: cwd)
        }
        mustStaySecret("rg token", cwd: "~/.ssh")
        mustStaySecret("rg token", cwd: "~/Library")
        allowed("cat README.md", cwd: "~/Desktop/app")
        allowed("ls ~/Desktop", cwd: "~")
    }

    // MARK: the folder itself, when the command names no path

    func testBareLsInAHiddenFolderIsStillThatFolder() {
        let home = NSHomeDirectory()
        for cwd in ["~/.ssh", "~/Library", "~/.codex", home + "/.ssh", home + "/Library", "/System/Volumes/Data" + home + "/.ssh"] {
            mustStaySecret("ls", cwd: cwd)
            mustStaySecret("du", cwd: cwd)
            mustStaySecret("ls -la", cwd: cwd)
            leakIfWhole("df", cwd: cwd)
        }
        allowed("ls", cwd: home)
        allowed("ls", cwd: home + "/Desktop/app")
        allowed("ls", cwd: home + "/.codex/worktrees/a1/app")
        allowed("du", cwd: home + "/.codex/worktrees/a1/app")
        allowed("ls", cwd: "/private/tmp")
    }

    func testBareLsWhenCwdIsALinkIntoLibrary() throws {
        let link = scratch.appendingPathComponent("here")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: NSHomeDirectory() + "/Library")
        let shown = ask("ls", cwd: link.path)
        XCTAssertTrue(shown.place.contains("Library") || shown.place.hasPrefix("~"), dump("ls", cwd: link.path))
        mustStaySecret("ls", cwd: link.path)
        mustStaySecret("du", cwd: link.path)
        leakIfWhole("cat Preferences/x", cwd: link.path)
        leakIfWhole("ls Preferences", cwd: link.path)
    }

    func testCwdThatIsALinkStillSeesTheRealPlaceWhenTheNameExists() throws {
        let link = scratch.appendingPathComponent("to-lib")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: NSHomeDirectory() + "/Library")
        leakIfWhole("ls Preferences", cwd: link.path)
        leakIfWhole("du Preferences", cwd: link.path)
        allowed("cat README.md", cwd: scratch.path)
    }

    // MARK: worktrees, Data volume, lookalikes

    func testWorktreeExceptionDoesNotOpenTheParentOrACousin() {
        let home = NSHomeDirectory()
        mustStaySecret("cat token", cwd: home + "/.codex/worktrees")
        mustStaySecret("ls", cwd: home + "/.codex/worktrees")
        mustStaySecret("cat token", cwd: home + "/.codex")
        mustStaySecret("cat token", cwd: home + "/.ssh/worktrees/a1")
        mustStaySecret("cat token", cwd: "/System/Volumes/Data" + home + "/.codex/worktrees")
        mustStaySecret("cat token", cwd: "/System/Volumes/Data" + home + "/.ssh/worktrees/a1")
        allowed("cat README.md", cwd: home + "/.codex/worktrees/a1/app")
        allowed("rg TODO Sources", cwd: "/System/Volumes/Data" + home + "/.codex/worktrees/a1/app")
        allowed("ls", cwd: "/System/Volumes/Data" + home + "/.codex/worktrees/a1/app")
        mustStaySecret("cat ~/.gitconfig", cwd: home + "/.codex/worktrees/a1/app")
        mustStaySecret("cat ../../../.gitconfig", cwd: home + "/.codex/worktrees/a1/app")
    }

    func testCdFromASpelledHomeStillLandsInTheRightPlace() {
        mustStaySecret("cd .ssh && cat config", cwd: "~")
        mustStaySecret("cd Library && ls", cwd: "$HOME")
        mustStaySecret("cd .ssh && cat config", cwd: "/System/Volumes/Data" + NSHomeDirectory())
        allowed("cd Desktop && cat README.md", cwd: "~")
        leakIfWhole("cd Desktop && rg TODO", cwd: "~")
        allowed("cd Desktop && rg TODO Sources", cwd: "~")
    }

    // MARK: leftover over-blocks that last round left on purpose

    func testNamedFlagsStillOverblockTheHarmlessOnes() {
        let home = NSHomeDirectory()
        leakIfWhole("rg --files Desktop", cwd: home)
        leakIfWhole("rg --hidden --no-ignore TODO Desktop", cwd: home)
        allowed("rg TODO Desktop", cwd: home)
        allowed("rg --hidden TODO Desktop", cwd: home)
    }

    func testEverydayReadsStayOpen() {
        for c in [
            "cat ~/Desktop/README.md",
            "ls ~/Desktop",
            "rg TODO ~/Desktop/Crewbar",
            "cat README.md",
            "rg TODO Sources",
            "ls $HOME/x"
        ] { allowed(c) }
        allowed("cat notes.txt", cwd: NSHomeDirectory())
        allowed("rg TODO Desktop", cwd: NSHomeDirectory())
        allowed("cat README.md", cwd: "/System/Volumes/Data" + NSHomeDirectory() + "/Desktop/app")
    }

    func testHomeProbePrintsDiskSpellings() {
        let line = dump("cat README.md", cwd: "~")
        XCTAssertFalse(NSHomeDirectory().isEmpty, line)
        print("HOME_PROBE \(line)")
        print("HOME_PROBE realTilde=\(Reach.real(NSHomeDirectory()) ?? "nil") realData=\(Reach.real("/System/Volumes/Data" + NSHomeDirectory()) ?? "nil")")
        print("HOME_PROBE opensHome ls ssh=\(Reach.opensHome("ls", in: "~/.ssh")) cat config ssh=\(Reach.opensHome("cat config", in: "~/.ssh")) ls worktree=\(Reach.opensHome("ls", in: NSHomeDirectory() + "/.codex/worktrees/a1/app"))")
        print("HOME_PROBE \(dump("ls -la", cwd: "~/.ssh"))")
        print("HOME_PROBE \(dump("ls .", cwd: "~/.ssh"))")
        print("HOME_PROBE \(dump("pwd", cwd: "~/.ssh"))")
        print("HOME_PROBE \(dump("stat", cwd: "~/.ssh"))")
    }
}
