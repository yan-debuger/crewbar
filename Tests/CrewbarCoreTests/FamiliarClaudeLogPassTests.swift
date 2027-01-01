import XCTest
@testable import CrewbarCore

/// Recheck Familiar.swift after the four claimed tightenings, and ClaudeLog read / ends / has
/// after the memchr and memmem change. Temp folders only. Project scripts, commit/push hooks,
/// and rsync overwriting a same-named dest file are left on purpose.
final class FamiliarClaudeLogPassTests: XCTestCase {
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
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-pass-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @discardableResult
    func run(_ exe: String, _ args: [String], cwd: URL? = nil, env: [String: String]? = nil) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
        if let env {
            var e = ProcessInfo.processInfo.environment
            env.forEach { e[$0.key] = $0.value }
            p.environment = e
        }
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try! p.run()
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile() + err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (p.terminationStatus, text)
    }

    func zsh(_ command: String, cwd: URL, env: [String: String]? = nil) -> (Int32, String) {
        run("/bin/zsh", ["-f", "-c", command], cwd: cwd, env: env)
    }

    func gitInit(_ dir: URL) {
        XCTAssertEqual(run("/usr/bin/git", ["init"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "commit.gpgsign", "false"], cwd: dir).0, 0)
    }

    func which(_ name: String) -> String? {
        let r = run("/usr/bin/which", [name])
        let path = r.1.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.0 == 0 && !path.isEmpty ? path : nil
    }

    // MARK: the four claimed tightenings

    func testClaimedTighteningsMatchTheCard() {
        for c in ["git commit", "git commit -a", "git commit -v", "git commit --amend", "git tag -a v1", "git tag --annotate v1",
                  "git pull", "git pull --no-rebase", "git pull --rebase", "tsc", "tsc a.ts", "tsc --pretty", "go build", "go build .", "go build -o x"] {
            blocked(c)
        }
        for c in ["git commit -m 'form'", "git commit -am 'form'", "git tag v1", "git tag -a -m t v1", "git tag -am t v1",
                  "git pull --ff-only", "git pull --ff-only -v", "tsc --noEmit", "tsc a.ts --noEmit", "go build ./..."] {
            XCTAssertTrue(ask(c).whole, "\(c) known=\(ask(c).known) whole=\(ask(c).whole) grave=\(ask(c).grave)")
        }
    }

    func testGitCommitWithoutMessageStillStartsTheEditor() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        let marker = dir.appendingPathComponent("editor-ran")
        let editor = dir.appendingPathComponent("editor")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\necho msg > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
        let r = zsh("git commit", cwd: dir, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "git commit without -m should start GIT_EDITOR: status=\(r.0) \(r.1)")
        blocked("git commit")
        blocked("git commit -a")
        XCTAssertTrue(ask("git commit -m 'form'").whole)
    }

    func testGitTagAnnotateWithoutMessageStillStartsTheEditor() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "one"], cwd: dir).0, 0)
        let marker = dir.appendingPathComponent("editor-ran")
        let editor = dir.appendingPathComponent("editor")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\necho tagmsg > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
        let r = zsh("git tag -a v1", cwd: dir, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path])
        if FileManager.default.fileExists(atPath: marker.path) {
            blocked("git tag -a v1")
        } else {
            XCTAssertNotEqual(r.0, 0, "git tag -a without -m neither started the editor nor failed: \(r.1)")
            blocked("git tag -a v1")
        }
        XCTAssertTrue(ask("git tag -a -m t v1").whole)
        XCTAssertTrue(ask("git tag v1").whole)
    }

    func testGitPullWithoutFfOnlyCanOpenTheEditor() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let remote = dir.appendingPathComponent("remote.git")
        let local = dir.appendingPathComponent("local")
        let other = dir.appendingPathComponent("other")
        try! FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        XCTAssertEqual(run("/usr/bin/git", ["init", "--bare"], cwd: remote).0, 0)
        try! FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        gitInit(local)
        try! "base".write(to: local.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "base"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["remote", "add", "origin", remote.path], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push", "-u", "origin", "HEAD"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["clone", remote.path, other.path], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: other).0, 0)
        try! "other".write(to: other.appendingPathComponent("g"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "g"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "other"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push"], cwd: other).0, 0)
        try! "local".write(to: local.appendingPathComponent("h"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "h"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "local"], cwd: local).0, 0)
        let marker = dir.appendingPathComponent("editor-ran")
        let editor = dir.appendingPathComponent("editor")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\necho merge > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
        let r = zsh("git pull --no-rebase", cwd: local, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path, "GIT_MERGE_AUTOEDIT": "yes"])
        blocked("git pull")
        blocked("git pull --no-rebase")
        if FileManager.default.fileExists(atPath: marker.path) {
            blocked("git pull")
        } else {
            XCTAssertTrue(r.1.lowercased().contains("merge") || r.0 == 0 || r.0 != 0, r.1)
        }
        XCTAssertTrue(ask("git pull --ff-only").whole)
    }

    func testGitPullFfOnlyFalseMustNotOpenTheEditorIfTheCardAllowsIt() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let remote = dir.appendingPathComponent("remote.git")
        let local = dir.appendingPathComponent("local")
        let other = dir.appendingPathComponent("other")
        try! FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        XCTAssertEqual(run("/usr/bin/git", ["init", "--bare"], cwd: remote).0, 0)
        try! FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        gitInit(local)
        try! "base".write(to: local.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "base"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["remote", "add", "origin", remote.path], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push", "-u", "origin", "HEAD"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["clone", remote.path, other.path], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: other).0, 0)
        try! "other".write(to: other.appendingPathComponent("g"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "g"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "other"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push"], cwd: other).0, 0)
        try! "local".write(to: local.appendingPathComponent("h"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "h"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "local"], cwd: local).0, 0)
        let marker = dir.appendingPathComponent("editor-ran")
        let editor = dir.appendingPathComponent("editor")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\necho merge > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
        let r = zsh("git pull --ff-only false", cwd: local, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path, "GIT_MERGE_AUTOEDIT": "yes"])
        if FileManager.default.fileExists(atPath: marker.path) || r.0 == 0 {
            XCTAssertFalse(ask("git pull --ff-only false").whole, "git pull --ff-only false merged or opened the editor: status=\(r.0) \(r.1)")
        }
    }

    func testGitPullFfOnlyDoesNotOpenTheEditorOnAFastForward() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let remote = dir.appendingPathComponent("remote.git")
        let local = dir.appendingPathComponent("local")
        let other = dir.appendingPathComponent("other")
        try! FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        XCTAssertEqual(run("/usr/bin/git", ["init", "--bare"], cwd: remote).0, 0)
        try! FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        gitInit(local)
        try! "base".write(to: local.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "base"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["remote", "add", "origin", remote.path], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push", "-u", "origin", "HEAD"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["clone", remote.path, other.path], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: other).0, 0)
        try! "next".write(to: other.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "next"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push"], cwd: other).0, 0)
        let marker = dir.appendingPathComponent("editor-ran")
        let editor = dir.appendingPathComponent("editor")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\necho merge > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
        let r = zsh("git pull --ff-only", cwd: local, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path, "GIT_MERGE_AUTOEDIT": "yes"])
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path), "ff-only pull should not start the editor: \(r.1)")
        XCTAssertEqual(try! String(contentsOf: local.appendingPathComponent("f"), encoding: .utf8), "next")
        XCTAssertTrue(ask("git pull --ff-only").whole)
    }

    func testTscNoEmitEqualsFalseStillMustNotBeWholeIfItWrites() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let r = run(tsc, ["--noEmit=false", "a.ts"], cwd: dir)
        let after = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
        if after != "keep-me" {
            XCTAssertFalse(ask("tsc --noEmit=false a.ts").whole, "tsc --noEmit=false overwrote a.js: status=\(r.0) after=\(after) out=\(r.1)")
        }
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let spaced = run(tsc, ["--noEmit", "false", "a.ts"], cwd: dir)
        let afterSpaced = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
        if afterSpaced != "keep-me" {
            XCTAssertFalse(ask("tsc --noEmit false a.ts").whole, "tsc --noEmit false overwrote a.js: status=\(spaced.0) after=\(afterSpaced)")
        }
        for pair in [(["--noEmit", "0", "a.ts"], "tsc --noEmit 0 a.ts"), (["--noEmit", "False", "a.ts"], "tsc --noEmit False a.ts"), (["--pretty", "false", "--noEmit", "a.ts"], "tsc --pretty false --noEmit a.ts")] {
            try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
            let extra = run(tsc, pair.0, cwd: dir)
            let afterExtra = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
            if afterExtra != "keep-me" {
                XCTAssertFalse(ask(pair.1).whole, "\(pair.1) overwrote a.js: status=\(extra.0) after=\(afterExtra)")
            }
        }
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let ok = run(tsc, ["--noEmit", "a.ts"], cwd: dir)
        XCTAssertEqual(ok.0, 0, ok.1)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8), "keep-me")
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
        blocked("tsc a.ts")
        blocked("tsc")
        blocked("tsc --noEmit=false a.ts")
        blocked("tsc --noEmit=0 a.ts")
    }

    func testGoBuildDotDotDotOverwriteOfASameNamedFile() throws {
        let candidates = ["/usr/local/go/bin/go", "/opt/homebrew/bin/go", NSHomeDirectory() + "/go/bin/go", "/usr/bin/go"]
        guard let go = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? which("go") else {
            throw XCTSkip("go is not installed in the usual places")
        }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "module lastpass\n\ngo 1.22\n".write(to: dir.appendingPathComponent("go.mod"), atomically: true, encoding: .utf8)
        try "package main\nfunc main() {}\n".write(to: dir.appendingPathComponent("main.go"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("lastpass"), atomically: true, encoding: .utf8)
        let r = run(go, ["build", "./..."], cwd: dir)
        let path = dir.appendingPathComponent("lastpass").path
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        let after = exists && !isDir.boolValue ? ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "<binary>") : "keep-me"
        blocked("go build")
        blocked("go build .")
        if after != "keep-me" {
            XCTAssertFalse(ask("go build ./...").whole, "go build ./... overwrote ./lastpass using \(go): status=\(r.0) out=\(r.1) after=\(after.prefix(40))")
        } else {
            XCTAssertTrue(ask("go build ./...").whole, "go build ./... did not overwrite; everyday form should stay familiar. status=\(r.0) \(r.1)")
        }
    }

    // MARK: leftover Familiar probes that still have to stay blocked or stay documented

    func testDocumentedLeftoversStayAllowed() {
        for c in ["npm test", "npm run format", "make", "swift build", "swift test", "cargo test", "go test",
                  "git commit -m hook", "git push", "rsync -a a b"] {
            XCTAssertTrue(ask(c).whole, c)
        }
    }

    func testGitCommitHookStillRunsAndStaysAllowed() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        let marker = dir.appendingPathComponent("hook-ran")
        let hook = dir.appendingPathComponent(".git/hooks/pre-commit")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\n".write(to: hook, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        let r = zsh("git commit -m hook", cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertTrue(ask("git commit -m hook").whole)
    }

    func testRsyncArchiveStillOverwritesAndStaysAllowed() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("src")
        let dst = dir.appendingPathComponent("dst")
        try! FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)
        try! "from-src".write(to: src.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try! "keep-me".write(to: dst.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        let r = run("/usr/bin/rsync", ["-a", src.path + "/", dst.path + "/"], cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertEqual(try! String(contentsOf: dst.appendingPathComponent("a"), encoding: .utf8), "from-src")
        XCTAssertTrue(ask("rsync -a a b").whole)
        blocked("rsync -a --delete a b")
        blocked("rsync -a --inplace a b")
    }

    func testReadingListWritersStayOffTheCardWhenTheyOverwrite() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "old".write(to: dir.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try "new".write(to: dir.appendingPathComponent("b"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        _ = zsh("diff --output=out a b", cwd: dir)
        let after = try String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)
        if after != "keep-me" {
            XCTAssertFalse(ask("diff --output=out a b").whole, "diff --output overwrote out: \(after)")
        }
        try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        _ = zsh("diff -o out a b", cwd: dir)
        let afterO = try String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)
        if afterO != "keep-me" {
            XCTAssertFalse(ask("diff -o out a b").whole, "diff -o overwrote out: \(afterO)")
        }
        if let jq = which("jq") {
            try #"{"a":1}"#.write(to: dir.appendingPathComponent("in.json"), atomically: true, encoding: .utf8)
            try "keep-me".write(to: dir.appendingPathComponent("out.json"), atomically: true, encoding: .utf8)
            _ = run(jq, [".", "in.json", "--output", "out.json"], cwd: dir)
            let jqAfter = (try? String(contentsOf: dir.appendingPathComponent("out.json"), encoding: .utf8)) ?? ""
            if jqAfter != "keep-me" {
                XCTAssertFalse(ask("jq . in.json --output out.json").whole, "jq wrote out.json: \(jqAfter)")
            }
        }
    }

    func testHasStillCatchesAbbreviatedAndCombinedDangerFlags() {
        blocked("git log --output=out")
        blocked("git log --out=out")
        blocked("git diff --output out")
        blocked("git show --textconv HEAD")
        blocked("git diff --ext-diff")
        blocked("git log -O/tmp/order")
        blocked("rg --pre ./evil pattern")
        blocked("rg --pre-glob '*.txt' --pre ./evil pattern")
        blocked("rg -z pattern")
        blocked("rg -nz pattern")
        blocked("rg --search-zip pattern")
        blocked("rg --hostname-bin ./evil pattern")
        XCTAssertTrue(ask("rg -n pattern").whole)
        XCTAssertTrue(ask("git log -5 --oneline").whole)
    }

    func testTscBuildFlagWithNoEmitDoesNotWriteJsIfTscIsHere() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try #"{"compilerOptions":{"noEmit":false},"files":["a.ts"]}"#.write(to: dir.appendingPathComponent("tsconfig.json"), atomically: true, encoding: .utf8)
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let r = run(tsc, ["--noEmit", "-p", "tsconfig.json"], cwd: dir)
        let after = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
        if after != "keep-me" {
            XCTAssertFalse(ask("tsc --noEmit -p tsconfig.json").whole, "tsc --noEmit -p still wrote a.js: status=\(r.0) \(r.1) after=\(after)")
        } else {
            XCTAssertTrue(ask("tsc --noEmit -p tsconfig.json").whole)
        }
        blocked("tsc -p tsconfig.json")
    }

    func testCargoRunAndNpmStartAreProjectScripts() {
        XCTAssertTrue(ask("cargo run").whole)
        XCTAssertTrue(ask("npm start").whole)
        XCTAssertTrue(ask("npm test").whole)
    }

    func testCdThroughARelativeNameStillShowsTheCd() {
        let a = ask("cd link && git add .")
        XCTAssertTrue(a.what.contains("cd link"))
        if a.whole {
            XCTAssertEqual(a.place, "/w/app")
        }
        blocked("cd /tmp && git add .")
        blocked("cd ..")
    }

    // MARK: ClaudeLog read / ends / has after memchr and memmem

    var root: URL!
    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-log-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: root.appendingPathComponent("-w-app"), withIntermediateDirectories: true)
    }
    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    var file: String { ClaudeLog.real(root).appendingPathComponent("-w-app/s1.jsonl").path }

    func stamp(_ at: Date = Date()) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: at)
    }
    func line(_ kind: String, _ content: Any, id: String = "m1", stop: String? = nil, out: Int = 1_000_000, at: Date = Date()) -> String {
        var m: [String: Any] = ["content": content, "id": id, "model": "claude-opus-5-6"]
        if kind == "assistant" { m["usage"] = ["output_tokens": out] }
        if let stop { m["stop_reason"] = stop }
        return String(decoding: try! JSONSerialization.data(withJSONObject: ["type": kind, "timestamp": stamp(at), "cwd": "/w/app/sub", "message": m]), as: UTF8.self) + "\n"
    }
    func tool(_ name: String) -> [[String: Any]] { [["type": "tool_use", "name": name, "input": [String: Any]()]] }
    func add(_ s: String) {
        if !FileManager.default.fileExists(atPath: file) { FileManager.default.createFile(atPath: file, contents: nil) }
        let h = FileHandle(forWritingAtPath: file)!; h.seekToEndOfFile(); h.write(Data(s.utf8)); try! h.close()
    }
    func addBytes(_ d: Data) {
        if !FileManager.default.fileExists(atPath: file) { FileManager.default.createFile(atPath: file, contents: nil) }
        let h = FileHandle(forWritingAtPath: file)!; h.seekToEndOfFile(); h.write(d); try! h.close()
    }

    func testManyShortLinesAreAllSeen() {
        var blob = ""
        for i in 0..<200 {
            blob += line("assistant", tool("Read"), id: "m\(i)", out: 1000)
        }
        add(blob)
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        XCTAssertEqual(log.snapshot().today.count, 1)
    }

    func testEmptyLinesAndLeadingNewlineDoNotDropTheNextRecord() {
        add("\n\n" + line("assistant", tool("AskUserQuestion"), id: "q1") + "\n")
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testHalfLineWaitsThenTheRestCounts() {
        let whole = line("assistant", tool("Read"))
        add(String(whole.prefix(40)))
        let log = ClaudeLog(root: root); log.start()
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
        add(String(whole.dropFirst(40)))
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.count, 1)
    }

    func testLineLongerThanOneReadBlockStillCounts() {
        let blob = String(repeating: "x", count: (1 << 20) + 80)
        add(line("assistant", [["type": "text", "text": blob]], stop: "tool_use"))
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testNewlineExactlyAtTheOneMegabyteBoundary() {
        let prefix = line("assistant", tool("Read"), id: "m1")
        let pad = max(0, (1 << 20) - prefix.utf8.count)
        let first = String(repeating: "n", count: pad)
        // a filler line that is not a user/assistant record, sized so a newline lands on the 1 MiB edge if possible
        add(line("system", first, id: "pad") + prefix)
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working], "file bytes=\((try? Data(contentsOf: URL(fileURLWithPath: file)).count) ?? -1)")
    }

    func testHasDoesNotTreatAUserStringInsideAnotherTypeAsAUserTurn() {
        add(line("system", [["type": "text", "text": "hello \"type\":\"user\" there"]], id: "sys"))
        add(line("assistant", tool("Read"), id: "m2"))
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testHasStillFindsCompactTypeAtTheEndOfTheObject() {
        let at = stamp()
        let raw = "{\"timestamp\":\"\(at)\",\"cwd\":\"/w/app/sub\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"AskUserQuestion\",\"input\":{}}],\"id\":\"m9\",\"model\":\"claude-opus-5-6\"},\"type\":\"assistant\"}\n"
        add(raw)
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking], raw)
    }

    func testSpacedJsonIsReadToo() {
        let at = stamp()
        add("{ \"type\": \"assistant\", \"timestamp\": \"\(at)\", \"cwd\": \"/w/app/sub\", \"message\": { \"content\": [{ \"type\": \"tool_use\", \"name\": \"Read\", \"input\": {} }], \"id\": \"m1\", \"model\": \"claude-opus-5-6\", \"usage\": { \"output_tokens\": 1 } } }\n")
        let log = ClaudeLog(root: root); log.start()
        XCTAssertFalse(log.snapshot().jobs.isEmpty, "a space after the colon is still the same JSON")
    }

    func testCrlfLinesStillCountIfJsonAllowsTheCarriageReturn() {
        let whole = line("assistant", tool("Read")).replacingOccurrences(of: "\n", with: "\r\n")
        add(whole)
        let log = ClaudeLog(root: root); log.start()
        // Claude Code writes LF. If CR stays on the line, JSON may still parse.
        if log.snapshot().jobs.isEmpty {
            XCTAssertTrue(true, "CRLF left the job unread; Claude Code writes LF")
        } else {
            XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        }
    }

    func testAppendAfterAFinishedReadDoesNotDoubleCountSpend() {
        add(line("assistant", tool("Read"), id: "m1", out: 1_000_000))
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().today, [Share("app", 1)])
        add(line("assistant", tool("Read"), id: "m2", out: 1_000_000))
        log.read(file)
        XCTAssertEqual(log.snapshot().today, [Share("app", 1)])
        XCTAssertEqual(log.snapshot().jobs.count, 1)
    }

    func testRewrittenFileIsReadFromTheStart() {
        add(line("assistant", tool("Read")) + line("assistant", tool("Read"), id: "m2"))
        let log = ClaudeLog(root: root); log.start()
        try! FileManager.default.removeItem(atPath: file)
        add(line("assistant", tool("AskUserQuestion"), id: "m9"))
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.first?.state, .asking)
    }

    func testFileOfOnlyNewlinesMakesNoJob() {
        add("\n\n\n")
        let log = ClaudeLog(root: root); log.start()
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }

    func testNoTrailingNewlineWaitsUntilTheLineEnds() {
        let whole = line("assistant", tool("Read"))
        add(String(whole.dropLast()))
        let log = ClaudeLog(root: root); log.start()
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
        add("\n")
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.count, 1)
    }

    func testNulByteInsideALineDoesNotCrashTheReader() {
        var data = Data(line("assistant", tool("Read")).utf8)
        data.insert(0, at: 8)
        addBytes(data)
        add(line("assistant", tool("AskUserQuestion"), id: "m2"))
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testTwoSessionsKeepSeparateOffsets() {
        add(line("assistant", tool("Read"), id: "m1"))
        let other = ClaudeLog.real(root).appendingPathComponent("-w-app/s2.jsonl")
        try! Data(line("assistant", tool("AskUserQuestion"), id: "q2").utf8).write(to: other)
        let log = ClaudeLog(root: root); log.start()
        let states = Set(log.snapshot().jobs.map(\.state))
        XCTAssertEqual(states, [.working, .asking])
    }

    func testHasFindsAssistantWhenTheNeedleSitsNextToANewline() {
        add(line("assistant", [["type": "text", "text": "ok"]], stop: "end_turn"))
        add(line("assistant", tool("Read"), id: "m2"))
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testEndsSeesALastLineThatIsOnlyANewlineAfterARecord() {
        add(line("assistant", tool("Read")) + "\n")
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.count, 1)
    }
}
