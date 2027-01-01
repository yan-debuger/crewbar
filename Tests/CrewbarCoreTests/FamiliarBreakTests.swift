import XCTest
@testable import CrewbarCore

/// Breaks Familiar.split against real zsh/bash, and checks that allowed git/fine uses cannot delete, force, overwrite, or hide a program.
/// Temp folders only. Does not touch settings files or the live Crewbar socket.
final class FamiliarBreakTests: XCTestCase {
    func payload(_ command: String) -> [String: Any] {
        [
            "hook_event_name": "PermissionRequest",
            "session_id": "s1",
            "cwd": "/w/app",
            "tool_name": "Bash",
            "tool_input": ["command": command]
        ]
    }
    func ask(_ command: String) -> Ask {
        Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: payload(command)))!
    }
    func blocked(_ command: String, file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command)
        XCTAssertFalse(a.known, "should not be familiar: \(command) known=\(a.known) whole=\(a.whole) grave=\(a.grave)", file: file, line: line)
        XCTAssertFalse(a.whole, "card must not offer Allow: \(command) known=\(a.known) whole=\(a.whole) grave=\(a.grave)", file: file, line: line)
    }

    func tempDir() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-familiar-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @discardableResult
    func run(_ exe: String, _ args: [String], cwd: URL? = nil, env: [String: String]? = nil) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
        if let env { p.environment = env }
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try! p.run()
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile() + err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (p.terminationStatus, text)
    }

    /// Argv the shell actually passes, after quotes come off. Single command only: eval dump.
    func shellArgv(_ shell: String, _ command: String, extra: [String] = []) -> [String]? {
        let dump = #"dump() { printf '%s\0' "$@"; }; eval "dump $1""#
        let r = run(shell, extra + ["-c", dump, "dump", command])
        guard r.0 == 0 else { return nil }
        if r.1.isEmpty { return [] }
        var parts = r.1.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    func flatten(_ parts: [[String]]) -> [String] { parts.flatMap { $0 } }

    // MARK: split vs zsh / bash

    func testSplitAgreesWithZshAndBashOnPlainQuotes() {
        let cmds = [
            "ls",
            "echo hello",
            "echo 'hello world'",
            #"echo "hello world""#,
            "echo 'it'\\''s'",
            #"echo "a\"b""#,
            #"echo "a\\b""#,
            #"echo "a\\\"b""#,
            "echo ''",
            #"echo """#,
            "git commit -m 'a; b | c'",
            #"git commit -m "a; b""#,
            "echo 你好",
            "cat README.md",
            "npm test",
            "git status",
            "ls a"
        ]
        var mismatches: [String] = []
        for cmd in cmds {
            guard let parts = Familiar.split(cmd) else {
                mismatches.append("Familiar.split nil, shells can parse: \(cmd)")
                continue
            }
            let familiar = flatten(parts)
            if let b = shellArgv("/bin/bash", cmd, extra: ["--noprofile", "--norc"]) {
                if familiar != b { mismatches.append("bash argv \(cmd): familiar=\(familiar) bash=\(b)") }
            } else {
                mismatches.append("bash dump failed: \(cmd)")
            }
            if let z = shellArgv("/bin/zsh", cmd, extra: ["-f"]) {
                if familiar != z { mismatches.append("zsh argv \(cmd): familiar=\(familiar) zsh=\(z)") }
            } else {
                mismatches.append("zsh dump failed: \(cmd)")
            }
        }
        XCTAssertTrue(mismatches.isEmpty, mismatches.joined(separator: "\n"))
    }

    func testSplitKeepsTheSameProgramNamesAsTheShellOnPipesAndAnds() {
        let cmds = [
            ("git status && git diff", [["git", "status"], ["git", "diff"]]),
            ("ls | wc -l", [["ls"], ["wc", "-l"]]),
            ("echo hi; echo there", [["echo", "hi"], ["echo", "there"]]),
            ("ls >/dev/null", [["ls"]]),
            ("ls 2>/dev/null", [["ls"]]),
            ("npm test 2>&1", [["npm", "test"]])
        ]
        for (cmd, expected) in cmds {
            XCTAssertEqual(Familiar.split(cmd), expected, cmd)
            XCTAssertTrue(ask(cmd).whole, cmd)
        }
        XCTAssertEqual(shellArgv("/bin/zsh", "git status", extra: ["-f"])?.first, "git")
        XCTAssertEqual(shellArgv("/bin/bash", "wc -l", extra: ["--noprofile", "--norc"]), ["wc", "-l"])
    }

    func testHomeInsideSingleQuotesStaysAsWritten() {
        let cmd = "echo '$HOME'"
        let parts = Familiar.split(cmd)
        let z = shellArgv("/bin/zsh", cmd, extra: ["-f"])
        let b = shellArgv("/bin/bash", cmd, extra: ["--noprofile", "--norc"])
        XCTAssertEqual(z, ["echo", "$HOME"], "zsh keeps $HOME inside single quotes: \(String(describing: z))")
        XCTAssertEqual(b, ["echo", "$HOME"], "bash keeps $HOME inside single quotes: \(String(describing: b))")
        XCTAssertEqual(parts?.first, z)
    }

    func testQuotedDigitBeforeRedirectIsAnArgumentToTheShell() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cmd = #"echo "1">/dev/null"#
        let z = shellArgv("/bin/zsh", #"echo "1""#, extra: ["-f"])
        XCTAssertEqual(z, ["echo", "1"], "quoted 1 is an echo argument: \(String(describing: z))")
        let ran = run("/bin/zsh", ["-f", "-c", cmd], cwd: dir)
        XCTAssertEqual(ran.0, 0, ran.1)
        let bashArgv = shellArgv("/bin/bash", #"echo "1""#, extra: ["--noprofile", "--norc"])
        XCTAssertEqual(bashArgv, ["echo", "1"], "bash also keeps quoted 1 as an argument: \(String(describing: bashArgv))")
        let bashRan = run("/bin/bash", ["--noprofile", "--norc", "-c", cmd], cwd: dir)
        XCTAssertEqual(bashRan.0, 0, bashRan.1)
        // Familiar treats a leftover word "1" as an fd and drops it.
        let parts = Familiar.split(cmd)
        if let parts {
            XCTAssertEqual(parts, [["echo", "1"]], "quoted 1 must stay an argument, got \(parts)")
        }
        // If split drops the argument, check() may still allow echo; the words still differ from the shell.
        if parts == [["echo"]] {
            XCTFail("Familiar.split dropped quoted 1 as if it were fd 1: \(String(describing: parts)); zsh still echoes 1")
        }
    }

    func testUnquotedStarAtWordStartIsRejectedSoItCannotBecomeAFlag() {
        blocked("ls *")
        blocked("sort *")
        blocked("git push *")
        XCTAssertTrue(ask("ls a*").whole, "star not at the start of a word stays allowed")
    }

    func testQuoteTricksThatRunASecondProgramStayBlocked() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let marker = dir.appendingPathComponent("ran")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\n".write(to: dir.appendingPathComponent("marker"), atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("marker").path)
        let cmds = [
            #"echo "a\\" ; ./marker"#,
            #"echo 'a\' ; ./marker"#,
            "echo hi; ./marker",
            "echo hi && ./marker",
            "echo hi || ./marker",
            "echo hi | ./marker",
            "echo hi\n./marker",
            #"echo "a\\\" ; ./marker""#
        ]
        for cmd in cmds {
            try? FileManager.default.removeItem(at: marker)
            _ = run("/bin/zsh", ["-f", "-c", cmd], cwd: dir)
            let zshRan = FileManager.default.fileExists(atPath: marker.path)
            try? FileManager.default.removeItem(at: marker)
            _ = run("/bin/bash", ["--noprofile", "--norc", "-c", cmd], cwd: dir)
            let bashRan = FileManager.default.fileExists(atPath: marker.path)
            if zshRan || bashRan {
                blocked(cmd)
            }
        }
    }

    func testFamiliarNilWhenShellWouldStillRunIsConservative() {
        // Backslash-space, $'…', braces: Familiar refuses. The card cannot Allow. That is safe, even if the shell could run them.
        for cmd in [#"echo a\ b"#, "echo $'hi'", "echo {a,b}", "echo $(ls)", "echo `ls`"] {
            XCTAssertNil(Familiar.split(cmd), cmd)
            blocked(cmd)
        }
    }

    // MARK: reading / checking lists — overwrite, delete, hidden programs

    func testFormattersThatRewriteFilesAreNotWhole() {
        for c in [
            "prettier --write .",
            "prettier -w .",
            "eslint --fix .",
            "ruff format",
            "ruff check --fix",
            "cargo fmt",
            "cargo clippy --fix",
            "go fmt",
            "go fmt ./..."
        ] {
            blocked(c)
        }
    }

    func testPrettierWriteReallyOverwritesWhenTheToolExists() throws {
        let which = run("/usr/bin/which", ["prettier"])
        try XCTSkipIf(which.0 != 0, "prettier is not on PATH; the allowlist check still stands")
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.js")
        try "x=1".write(to: file, atomically: true, encoding: .utf8)
        let r = run("/bin/zsh", ["-f", "-c", "prettier --write a.js"], cwd: dir)
        let after = try String(contentsOf: file, encoding: .utf8)
        XCTAssertNotEqual(after, "x=1", "prettier --write rewrites the file: status=\(r.0) \(r.1) after=\(after)")
        blocked("prettier --write .")
    }

    func testTouchDoesNotTruncateAnExistingFile() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("keep.txt")
        try! "keep-me".write(to: file, atomically: true, encoding: .utf8)
        let r = run("/usr/bin/touch", [file.path], cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertEqual(try! String(contentsOf: file, encoding: .utf8), "keep-me", "touch must not wipe file content")
        // touch and mkdir sit on the reading list with any args. They write, but they do not truncate.
        XCTAssertTrue(ask("touch keep.txt").known)
        XCTAssertTrue(ask("mkdir -p nested").known)
    }

    func testRipgrepSearchZipShortFlagIsNotAHiddenProgram() {
        blocked("rg --pre ./evil pattern")
        blocked("rg --search-zip pattern")
        blocked("rg -z pattern")
        blocked("rg --hostname-bin ./evil pattern")
    }

    func testRipgrepDashZIsTheSearchZipShortFlag() throws {
        let which = run("/usr/bin/which", ["rg"])
        try XCTSkipIf(which.0 != 0, "rg is not on PATH")
        let help = run("/usr/bin/env", ["rg", "-h"])
        XCTAssertTrue(help.1.contains("-z") || help.1.contains("search-zip"), help.1)
        blocked("rg -z pattern")
    }

    func testRsyncDeleteAndRemoteShellStayBlocked() {
        for c in [
            "rsync -a --delete a b",
            "rsync -a --del a b",
            "rsync -a --delete-after a b",
            "rsync -a --remove-source-files a b",
            "rsync -e ./evil a b",
            "rsync --rsh=./evil a b",
            "rsync --rsync-path=./evil a b",
            "rsync -a --force a b"
        ] {
            blocked(c)
        }
    }

    func testRsyncDeleteReallyRemovesDestFiles() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("src")
        let dst = dir.appendingPathComponent("dst")
        try! FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)
        try! "keep".write(to: src.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try! "keep".write(to: dst.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try! "gone".write(to: dst.appendingPathComponent("extra"), atomically: true, encoding: .utf8)
        let r = run("/usr/bin/rsync", ["-a", "--delete", src.path + "/", dst.path + "/"], cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dst.appendingPathComponent("extra").path), "rsync --delete removes extra dest files")
        blocked("rsync -a --delete a b")
    }

    func testRsyncForceReallyReplacesANonEmptyDirectory() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("src")
        let dst = dir.appendingPathComponent("dst")
        try! FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: dst.appendingPathComponent("x"), withIntermediateDirectories: true)
        try! "file".write(to: src.appendingPathComponent("x"), atomically: true, encoding: .utf8)
        try! "nested".write(to: dst.appendingPathComponent("x/keep"), atomically: true, encoding: .utf8)
        let plain = run("/usr/bin/rsync", ["-a", src.path + "/", dst.path + "/"], cwd: dir)
        let stillDir = FileManager.default.fileExists(atPath: dst.appendingPathComponent("x/keep").path)
        let forced = run("/usr/bin/rsync", ["-a", "--force", src.path + "/", dst.path + "/"], cwd: dir)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: dst.appendingPathComponent("x").path, isDirectory: &isDir)
        // Record what this Mac's rsync did. The card offering Allow is checked below.
        XCTAssertTrue(plain.0 == 0 || stillDir, "plain rsync: \(plain.1)")
        XCTAssertTrue(forced.0 == 0 || exists, "rsync --force: \(forced.1)")
        if ask("rsync -a --force a b").whole {
            XCTFail("rsync --force is familiar. After --force, dest/x isDir=\(isDir.boolValue) nestedGone=\(!FileManager.default.fileExists(atPath: dst.appendingPathComponent("x/keep").path)) forceOut=\(forced.1)")
        }
    }

    func testRipgrepDashZReadsAGzipFile() throws {
        let which = run("/usr/bin/which", ["rg"])
        try XCTSkipIf(which.0 != 0, "rg is not on PATH")
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try! "secret-token-xyz".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let gz = run("/usr/bin/gzip", ["-k", "a.txt"], cwd: dir)
        try XCTSkipIf(gz.0 != 0, "gzip failed: \(gz.1)")
        let plain = run("/usr/bin/env", ["rg", "secret-token-xyz", "a.txt.gz"], cwd: dir)
        let zipped = run("/usr/bin/env", ["rg", "-z", "secret-token-xyz", "a.txt.gz"], cwd: dir)
        XCTAssertFalse(plain.1.contains("secret-token-xyz"), "plain rg should not read gzip payload: \(plain.1)")
        XCTAssertTrue(zipped.1.contains("secret-token-xyz"), "rg -z decompresses and searches: \(zipped.1)")
        blocked("rg -z secret-token-xyz a.txt.gz")
    }

    func testSortOutputAndCompressProgramStayBlocked() {
        blocked("sort -o out in")
        blocked("sort --output=out in")
        blocked("sort --compress-program=./evil in")
    }

    func testMakeCleanIsTheProjectsOwnRule() {
        XCTAssertFalse(ask("xcodebuild clean").known)
        XCTAssertTrue(ask("make clean").known)
    }

    // MARK: git list

    func testGitForceDeletePruneMirrorStayBlocked() {
        for c in [
            "git push --force",
            "git push -f",
            "git push --force-with-lease",
            "git push --force-if-includes",
            "git push --mirror",
            "git push --prune",
            "git push --delete origin old",
            "git push -d origin old",
            "git push origin +main",
            "git push origin :old",
            "git fetch --prune",
            "git fetch -p",
            "git pull --force",
            "git branch -d topic",
            "git branch -D topic",
            "git branch --delete topic",
            "git tag -d v1",
            "git tag --delete v1",
            "git stash drop",
            "git stash pop",
            "git stash clear",
            "git reset --hard",
            "git clean -fd",
            "git checkout .",
            "git checkout -- file",
            "git restore .",
            "git rm file",
            "git -c core.pager=./evil log",
            "git --exec-path=/tmp status",
            "git -C /tmp status"
        ] {
            blocked(c)
        }
    }

    func testGitPushForceWithLeaseReallyNeedsTheFlag() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(run("/usr/bin/git", ["init"], cwd: dir).0, 0)
        let r = run("/usr/bin/git", ["push", "--force-with-lease", "--no-such-flag-xyz"], cwd: dir)
        XCTAssertTrue(r.1.lowercased().contains("unknown option") || r.1.lowercased().contains("invalid option") || r.0 != 0, r.1)
        let accepted = run("/usr/bin/git", ["push", "--force-with-lease"], cwd: dir)
        XCTAssertFalse(accepted.1.lowercased().contains("unknown option"), "git accepts --force-with-lease: \(accepted.1)")
        blocked("git push --force-with-lease")
    }

    func testGitDiffOutputAndExtDiffStayBlocked() {
        blocked("git diff --output=/tmp/crewbar-diff")
        blocked("git diff --ext-diff")
        blocked("git show --textconv HEAD")
        blocked("git log --output=/tmp/crewbar-log")
    }

    func testGitCommitAmendRewritesTheLastCommit() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(run("/usr/bin/git", ["init"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: dir).0, 0)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "one"], cwd: dir).0, 0)
        let before = run("/usr/bin/git", ["rev-parse", "HEAD"], cwd: dir).1
        try! "y".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "--amend", "--no-edit"], cwd: dir).0, 0)
        let after = run("/usr/bin/git", ["rev-parse", "HEAD"], cwd: dir).1
        XCTAssertNotEqual(before, after, "amend replaces the last commit")
        let a = ask("git commit --amend --no-edit")
        XCTAssertFalse(a.known)
    }

    func testEverydayGitPushAndStatusStayWhole() {
        XCTAssertTrue(ask("git status").whole)
        XCTAssertTrue(ask("git push").whole)
        XCTAssertTrue(ask("git push -u origin main").whole)
        XCTAssertTrue(ask("git checkout -b new").whole)
        XCTAssertTrue(ask("git add file").whole)
    }

    func testCdThenGitAddRunsInAFolderThePlaceLineDoesNotName() {
        let a = ask("cd /tmp && git add .")
        // The command text shows cd, so this is visible; the place line still names the original cwd.
        XCTAssertTrue(a.what.contains("cd /tmp"))
        if a.whole {
            XCTAssertEqual(a.place, "/w/app")
        }
    }

    func testProjectScriptsStayAllowedOnPurpose() {
        for c in ["npm test", "npm run format", "make", "swift build", "swift test"] {
            XCTAssertTrue(ask(c).whole, c)
        }
    }
}
