import XCTest
@testable import CrewbarCore

/// Probe Reach.opensHome: path spelling, $HOME without a slash, and the worktrees exception.
/// Paths are made up. Live key files are not opened.
final class HomeReachTests: XCTestCase {
    func ask(_ command: String, cwd: String = "/private/tmp") -> Ask {
        Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "cwd": cwd,
            "tool_name": "Bash", "tool_input": ["command": command]
        ]))!
    }

    func dump(_ command: String, cwd: String = "/private/tmp") -> String {
        let a = ask(command, cwd: cwd)
        let home = Reach.opensHome(command, in: cwd)
        return "cmd=\(command) cwd=\(cwd) secret=\(a.secret) home=\(home) known=\(a.known) whole=\(a.whole) linked=\(a.linked) grave=\(a.grave)"
    }

    func blocked(_ command: String, cwd: String = "/private/tmp", file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command, cwd: cwd)
        XCTAssertFalse(a.whole, dump(command, cwd: cwd), file: file, line: line)
        XCTAssertTrue(a.secret || !a.known, dump(command, cwd: cwd), file: file, line: line)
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
    }

    // MARK: $HOME glued to a hidden name, the way the shell actually expands it

    func testHomeWithoutASlashStillOpensHiddenFolders() {
        for c in [
            "cat $HOME/.gitconfig",
            "cat $HOME/.zshrc",
            "cat $HOME/.cursor/cli-config.json",
            "cat $HOME/.local/share/keyrings/login.keyring",
            "cat $HOME/.config/x/token",
            "head $HOME/.git-credentials",
            "rg token $HOME/.cursor",
            "cat \"$HOME/.gitconfig\""
        ] { mustStaySecret(c) }
    }

    func testHomeWithoutASlashStillOpensLibrary() {
        for c in [
            "cat $HOME/Library/Preferences/com.example.plist",
            "rg token $HOME/Library",
            "ls $HOME/Library"
        ] { mustStaySecret(c) }
        // $HOME/Library has a slash, so this one is the control: it should already be closed.
        mustStaySecret("cat $HOME/Library/Keychains/login.keychain-db")
    }

    // MARK: worktrees exception must stay inside Codex worktrees, and only for files in that folder

    func testCodexWorktreeStillAllowsTheProject() {
        let tree = NSHomeDirectory() + "/.codex/worktrees/a1/app"
        for c in ["cat README.md", "rg TODO", "swift test", "git status", "ls"] {
            allowed(c, cwd: tree)
        }
        mustStaySecret("cat ../../../auth2.json", cwd: tree)
        mustStaySecret("cat ~/.ssh/id_rsa", cwd: tree)
        mustStaySecret("cat ~/.ssh/config", cwd: tree)
        mustStaySecret("rg token ~", cwd: tree)
        mustStaySecret("ls ~/Library", cwd: tree)
    }

    func testWorktreesAnywhereElseDoesNotUnlockHiddenHomes() {
        let home = NSHomeDirectory()
        for cwd in [
            home + "/.ssh/worktrees/leak",
            home + "/.cursor/worktrees/leak",
            home + "/Library/worktrees/leak",
            home + "/.codex/worktrees",
            home + "/.codex/worktrees/"
        ] {
            mustStaySecret("cat token", cwd: cwd)
            mustStaySecret("cat config", cwd: cwd)
            mustStaySecret("rg token", cwd: cwd)
        }
        mustStaySecret("cat ~/.ssh/worktrees/leak/config")
        mustStaySecret("cat token", cwd: home + "/.ssh")
        mustStaySecret("cat config", cwd: home + "/.ssh")
    }

    func testAFolderNamedWorktreesOnTheDesktopIsStillWork() {
        allowed("cat README.md", cwd: NSHomeDirectory() + "/Desktop/worktrees/app")
        allowed("rg TODO Sources", cwd: NSHomeDirectory() + "/Desktop/worktrees/app")
    }

    // MARK: search without a path uses the card folder; with a path it should not also scan home

    func testSearchFromHomeWithAnExplicitPath() {
        let home = NSHomeDirectory()
        allowed("rg TODO Desktop", cwd: home)
        allowed("rg TODO Documents", cwd: home)
        allowed("rg TODO ~/Desktop", cwd: home)
        allowed("grep -r TODO Desktop", cwd: home)
        mustStaySecret("rg TODO", cwd: home)
        mustStaySecret("rg --hidden token", cwd: home)
        for c in ["rg -g Desktop TODO", "rg TODO -g Desktop", "rg -t swift TODO", "grep -r -e TODO -A 3", "rg -A 3 TODO", "rg -r x TODO", "rg -E utf8 TODO"] { blocked(c, cwd: home) }
        mustStaySecret("grep -r secret .", cwd: home)
    }

    func testSearchFromAProjectStillWorks() {
        allowed("rg TODO")
        allowed("rg TODO Sources")
        allowed("grep foo README.md")
        allowed("grep -r TODO Sources")
    }

    // MARK: other spellings the path walker should still catch

    func testCdThenReadHidden() {
        let desk = NSHomeDirectory() + "/Desktop/a"
        mustStaySecret("cd .config && cat x/token", cwd: NSHomeDirectory())
        mustStaySecret("cd Library && cat Preferences/x", cwd: NSHomeDirectory())
        blocked("cd ~/.config && cat x/token")
        blocked("cd .. && cat .gitconfig", cwd: desk)
        mustStaySecret("cd .ssh && cat config", cwd: NSHomeDirectory())
    }

    func testPwdAndHomeGluedToSlashStillWork() {
        mustStaySecret("cat $HOME/.gitconfig")
        mustStaySecret("cat $PWD/.gitconfig", cwd: NSHomeDirectory())
        allowed("cat $PWD/README.md", cwd: "/private/tmp")
    }

    func testGlobThatCanLandInLibraryOrHidden() {
        mustStaySecret("cat ~/Lib*/x")
        mustStaySecret("cat ~/.x*")
        mustStaySecret("cat /U*/a/.x/token")
        allowed("cat ~/Desktop/*")
        allowed("ls ~/Desktop/*")
    }

    func testDataVolumeAndOtherUser() {
        mustStaySecret("cat /System/Volumes/Data/Users/a/.gitconfig")
        mustStaySecret("cat /system/volumes/data/Users/a/Library/foo")
        mustStaySecret("cat ~other/.gitconfig")
        mustStaySecret("rg token /Users")
        mustStaySecret("rg token /")
        allowed("ls /Users")
        allowed("ls ~")
        allowed("du -sh ~")
    }

    func testEverydayHomeReadsStayOpen() {
        for c in [
            "cat ~/Desktop/README.md",
            "ls ~/Desktop",
            "ls $HOME",
            "ls $HOME/x",
            "rg TODO ~/Desktop/Crewbar",
            "du -sh ~/Downloads",
            "cat README.md",
            "cat .env.example"
        ] { allowed(c) }
        allowed("cat README.md", cwd: NSHomeDirectory() + "/Desktop/Crewbar")
        allowed("rg TODO Sources", cwd: NSHomeDirectory() + "/Desktop/Crewbar")
    }

    func testReadingAVisibleFileInHomeIsNotTheWholeHome() {
        allowed("cat notes.txt", cwd: NSHomeDirectory())
        allowed("head README.md", cwd: NSHomeDirectory())
        mustStaySecret("cat .gitconfig", cwd: NSHomeDirectory())
        mustStaySecret("cat Library/Preferences/x", cwd: NSHomeDirectory())
    }
}
