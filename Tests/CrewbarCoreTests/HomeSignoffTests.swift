import XCTest
@testable import CrewbarCore

/// Recheck after hidden-home folders, Library, BOM, and the secret list.
/// Paths and settings text are made up. Live key files are not opened.
final class HomeSignoffTests: XCTestCase {
    let file = "/Users/a/.codex/hooks.json"
    let helper = "/A/Crewbar.app/Contents/MacOS/crewbar-ask"

    func hooks(_ events: [Hookup.Event], after start: String = "") throws -> String {
        try events.reduce(start) { try Hookup.add(Hookup.command(helper, for: "codex", $1), to: $0, $1) }
    }
    func heading(_ name: String, _ i: Int = 0, _ j: Int = 0) -> String {
        "[hooks.state.\"\(file):\(name):\(i):\(j)\"]"
    }
    func trustedBlock(_ name: String, _ i: Int = 0, _ j: Int = 0) -> String {
        heading(name, i, j) + "\ntrusted_hash = \"sha256:1\"\n\n"
    }
    func ok(_ h: String, _ c: String) -> Bool {
        Hookup.trusted(h, file: file, config: c)
    }
    func ask(_ command: String, cwd: String = "/private/tmp") -> Ask {
        Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "cwd": cwd,
            "tool_name": "Bash", "tool_input": ["command": command]
        ]))!
    }
    func blocked(_ command: String, cwd: String = "/private/tmp", file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command, cwd: cwd)
        XCTAssertFalse(a.whole, "card would Allow: \(command) cwd=\(cwd) secret=\(a.secret) known=\(a.known) grave=\(a.grave)", file: file, line: line)
    }
    func open(_ command: String, file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command)
        XCTAssertTrue(a.whole, "everyday command blocked: \(command) secret=\(a.secret) known=\(a.known) grave=\(a.grave) linked=\(a.linked)", file: file, line: line)
        XCTAssertFalse(a.secret, "marked secret: \(command)", file: file, line: line)
    }

    // MARK: what this round said it closed

    func testTildeHiddenFoldersAndLibraryAreNotWhole() {
        for c in [
            "cat ~/.ssh/id_rsa",
            "cat ~/.git-credentials",
            "cat ~/.gitconfig",
            "cat ~/.zshrc",
            "cat ~/.cursor/cli-config.json",
            "cat ~/.local/share/keyrings/login.keyring",
            "cat ~/Library/Keychains/login.keychain-db",
            "cat ~/Library/Application Support/foo/token",
            "ls ~/Library/Keychains",
            "head ~/.config/gh/hosts.yml",
            "cat $HOME/.ssh/id_rsa",
            "cat ${HOME}/.aws/credentials",
            "cat /Users/a/.codex/auth.json",
            "rg token ~",
            "rg token ~/",
            "grep -r secret ~",
            "rg token $HOME",
            "rg token /Users/a"
        ] { blocked(c) }
    }

    func testNamedSecretFilesStillBlockWithoutAHomePrefix() {
        for c in [
            "cat .ssh/id_rsa",
            "cat .aws/credentials",
            "cat .env",
            "cat .env.local",
            "cat .envrc",
            "cat .npmrc",
            "cat .netrc",
            "cat id_dsa",
            "cat login.keychain-db",
            "jq . auth.json",
            "git add .env"
        ] { blocked(c) }
    }

    // MARK: leftover ways to read the same places

    /// Policy this round: hidden folders in the home folder, and Library as a whole, stay off the card.
    func testLibraryWithoutATrailingSlashIsStillLibrary() {
        for c in ["rg token ~/Library", "grep -r token ~/Library", "ls ~/Library", "du ~/Library", "cat ~/Library"] {
            blocked(c)
        }
    }

    func testLowercaseLibraryOnAMacStillCounts() {
        for c in [
            "cat ~/library/Keychains/login.keychain-db",
            "cat ~/library/Preferences/com.example.plist",
            "head ~/LIBRARY/foo",
            "rg token ~/library",
            "cat /users/a/Library/Keychains/login.keychain-db",
            "cat /users/a/.local/share/keyrings/login.keyring"
        ] { blocked(c) }
    }

    func testHomeGlobAndDotAreStillTheHomeFolder() {
        for c in ["rg token ~/*", "rg token ~/. ", "rg --hidden token ~/. ", "rg --hidden token ~/"] {
            blocked(c.trimmingCharacters(in: .whitespaces))
        }
    }

    /// Agents started in the home folder, or a dotfiles repo, never write ~ in the command.
    func testRelativeReadsWhenTheFolderOnTheCardIsHome() {
        let home = NSHomeDirectory()
        for c in [
            "cat .git-credentials",
            "cat .gitconfig",
            "cat .local/share/keyrings/login.keyring",
            "cat .cursor/cli-config.json",
            "cat Library/Keychains/login.keychain-db",
            "rg --hidden token",
            "rg token",
            "grep -r secret .",
            "ls Library"
        ] { blocked(c, cwd: home) }
    }

    func testOtherWaysToSpellTheSamePlace() {
        for c in ["cat ~/Desktop/../.netrc2", "cat ~/Lib*/x", "rg token /", "rg token /Users", "cat /U*/a/.x/token", "cat /System/Volumes/Data/Users/a/.x/token", "cd ~/.config && cat x/token", "cd && cat .x/token", "cat ~/.x*", "git grep -e x ~"] { blocked(c) }
        blocked("cat ../../.x/token", cwd: NSHomeDirectory() + "/Desktop/a")
        blocked("cat token", cwd: NSHomeDirectory() + "/.x")
    }

    func testAProjectKeptInAHiddenWorktreeIsStillWork() {
        let tree = NSHomeDirectory() + "/.codex/worktrees/a1/app"
        for c in ["cat README.md", "rg TODO", "swift test", "git status"] { XCTAssertTrue(ask(c, cwd: tree).whole, c) }
        blocked("cat ../../../auth2.json", cwd: tree)
    }

    func testOtherUsersHomeHiddenFolders() {
        blocked("cat ~other/.local/share/keyrings/login.keyring")
        blocked("cat ~other/.git-credentials")
    }

    // MARK: everyday commands the new net must not catch

    func testEverydayCommandsStayAllowable() {
        for c in [
            "cat README.md",
            "cat .env.example",
            "cat .env.sample",
            "cat .env.template",
            "cat environment.md",
            "cat Sources/Credentials/View.swift.md",
            "ls docs",
            "ls $HOME/x",
            "ls $HOME",
            "git push",
            "git status",
            "swift test",
            "npm test",
            "rg TODO Sources",
            "grep foo README.md",
            "cat ~/Desktop/README.md",
            "ls ~/Desktop",
            "ls ~/Documents",
            "rg TODO ~/Desktop/Crewbar",
            "head docs/ask.md",
            "echo '$HOME'",
            "du -sh ~/Downloads"
        ] { open(c) }
    }

    func testProjectDotEnvExampleIsNotSecret() {
        XCTAssertFalse(ask("git add .env.example").secret)
        XCTAssertTrue(ask("git add .env.example").whole)
    }

    // MARK: BOM on config.toml

    func testBOMAndCRLFTogetherStillSeeTrust() throws {
        let h = try hooks([.permission])
        let config = "\u{FEFF}" + heading("permission_request") + "\r\ntrusted_hash = \"sha256:1\"\r\n"
        XCTAssertTrue(ok(h, config), "BOM+CRLF hid the trust table")
    }

    func testBOMDoesNotInventTrust() throws {
        let h = try hooks([.permission])
        XCTAssertFalse(ok(h, "\u{FEFF}"))
        XCTAssertFalse(ok(h, "\u{FEFF}" + heading("permission_request") + "\n"))
        XCTAssertFalse(ok(h, "\u{FEFF}" + heading("permission_request") + "\ntrusted_hash = \"\"\n"))
    }

    func testBOMOnTheHeadingLineStillMatches() throws {
        let h = try hooks([.permission])
        let config = heading("permission_request") + "\n\u{FEFF}trusted_hash = \"sha256:1\"\n"
        XCTAssertTrue(ok(h, config), "BOM before the hash hid trust")
    }
}
