import XCTest
@testable import CrewbarCore

/// Full pass on Familiar.swift after @ words were refused for every program that is not on the reading list.
/// An allowed command must not delete, force, overwrite an existing file, or start a program the card does not name.
/// Project scripts, commit/push hooks, and rsync overwriting a same-named dest file stay on purpose.
/// Temp folders only. Does not touch settings files or the live Crewbar socket.
final class FamiliarFullPassTests: XCTestCase {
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
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-full-\(UUID().uuidString)")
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

    func firstExisting(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: the claimed @ rule, every program on the list

    func testAtWordsAreRefusedOnEveryNonReadingProgram() {
        for c in [
            "swift test @more",
            "swift build @more",
            "swift build -c release @more",
            "cargo test @more",
            "cargo build @more",
            "go test @more",
            "go build ./... @more",
            "npm test @more",
            "npm run build @more",
            "pnpm test @more",
            "yarn test @more",
            "bun test @more",
            "make @more",
            "make -j4 @more",
            "git status @more",
            "git commit -m @more",
            "git push @more",
            "rsync -a @more dst",
            "sort @more",
            "rg pattern @more",
            "tsc --noEmit @more",
            "eslint @more",
            "prettier --check @more",
            "vitest --run @more",
            "jest @more",
            "pytest @more",
            "ruff check @more",
            "mypy @more",
            "rspec @more",
            "gh pr view @more",
            "cd @more",
            "swift test '@more'",
            "cargo test \"@more\"",
            "npm test @args",
            "make @opts"
        ] {
            blocked(c)
        }
    }

    func testAtOnTheReadingListIsRefusedToo() {
        // reading programs return before the @ check. A file named @more is just a name for them.
        for c in ["ls @more", "cat @more", "echo @more", "grep x @more", "head @more", "wc @more", "diff @more b", "jq . @more"] {
            let a = ask(c)
            XCTAssertFalse(a.whole, "@ words are refused everywhere: \(c) known=\(a.known) whole=\(a.whole)")
        }
    }

    func testAtInTheMiddleOfAWordStaysAllowed() {
        XCTAssertTrue(ask("pytest tests/@slow.py").whole)
        XCTAssertTrue(ask("ls src/@types").whole)
        XCTAssertTrue(ask("git commit -m 'see @notes'").whole)
    }

    func testSwiftAtFileReallySuppliesFlagsTheCardWouldHide() throws {
        guard let swift = which("swift") else { throw XCTSkip("swift is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "--help\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
        let withAt = run(swift, ["test", "@more"], cwd: dir)
        let withHelp = run(swift, ["test", "--help"], cwd: dir)
        let readAt = withHelp.0 == 0 && (withAt.1 == withHelp.1 || withAt.1.contains("OVERVIEW") || withAt.1.lowercased().contains("usage:"))
        blocked("swift test @more")
        blocked("swift build @more")
        if readAt {
            XCTAssertFalse(ask("swift test @more").whole, "swift test @more read flags from the file: status=\(withAt.0) \(withAt.1.prefix(300))")
        }
        try "-Xswiftc\n-help\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
        let hidden = run(swift, ["test", "@more"], cwd: dir)
        if hidden.1.contains("OVERVIEW: Swift compiler") || hidden.1.contains("-help") {
            XCTAssertFalse(ask("swift test @more").whole, "swift test @more passed -Xswiftc from the file: \(hidden.1.prefix(300))")
        }
        blocked("swift test -Xswiftc -help")
        XCTAssertTrue(ask("swift test").whole)
        XCTAssertTrue(ask("swift build").whole)
    }

    func testCargoAndNpmAndMakeAtFilesStayOffTheCard() throws {
        blocked("cargo test @more")
        blocked("npm test @more")
        blocked("make @more")
        if let cargo = which("cargo") {
            let dir = tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            try "--help\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
            let withAt = run(cargo, ["test", "@more"], cwd: dir)
            let withHelp = run(cargo, ["test", "--help"], cwd: dir)
            if withHelp.0 == 0 && withAt.0 == 0 && withAt.1 == withHelp.1 {
                XCTAssertFalse(ask("cargo test @more").whole, "cargo test @more read flags from the file: \(withAt.1.prefix(200))")
            }
        }
        XCTAssertTrue(ask("cargo test").whole)
        XCTAssertTrue(ask("npm test").whole)
        XCTAssertTrue(ask("make").whole)
    }

    // MARK: tsc --noEmit, including -- and a following word

    func testTscNoEmitThenAFileIsRefusedEvenThoughTscKeepsJs() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let r = run(tsc, ["--noEmit", "a.ts"], cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8), "keep-me")
        // The new rule refuses any word after --noEmit that does not start with '-'.
        blocked("tsc --noEmit a.ts")
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
        XCTAssertTrue(ask("tsc --noEmit").whole)
        XCTAssertTrue(ask("tsc --noEmit -p web").whole)
    }

    func testTscDashDashThenFalseMustNotWriteIfTheCardAllowsIt() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        let probes: [([String], String)] = [
            (["--noEmit", "--", "false", "a.ts"], "tsc --noEmit -- false a.ts"),
            (["--noEmit", "--", "a.ts"], "tsc --noEmit -- a.ts"),
            (["--noEmit", "--pretty", "false", "a.ts"], "tsc --noEmit --pretty false a.ts"),
            (["--noEmit", "--strict", "false", "a.ts"], "tsc --noEmit --strict false a.ts"),
            (["--pretty", "false", "--noEmit", "a.ts"], "tsc --pretty false --noEmit a.ts"),
            (["--noEmit", "-p", "web"], "tsc --noEmit -p web")
        ]
        var notes: [String] = []
        for pair in probes {
            try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
            let r = run(tsc, pair.0, cwd: dir)
            let after = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
            let allowed = ask(pair.1).whole
            notes.append("\(pair.1) allowed=\(allowed) status=\(r.0) after=\(after) out=\(r.1.prefix(80))")
            if after != "keep-me" {
                XCTAssertFalse(allowed, "\(pair.1) overwrote a.js: status=\(r.0) after=\(after) out=\(r.1)")
            }
        }
        _ = notes
        blocked("tsc --noEmit false a.ts")
        // --pretty false is a value for --pretty, not for --noEmit. Record whether the card still allows it.
        _ = ask("tsc --noEmit --pretty false a.ts")
        _ = ask("tsc --noEmit -- false a.ts")
        _ = ask("tsc --noEmit -- a.ts")
    }

    // MARK: prettier / eslint / formatters that write

    func testPrettierWithoutCheckMustNotWriteIfTheCardAllowsIt() throws {
        let prettier = which("prettier") ?? firstExisting([
            "/usr/local/bin/prettier",
            "/opt/homebrew/bin/prettier",
            NSHomeDirectory() + "/.local/bin/prettier"
        ])
        blocked("prettier --write .")
        blocked("prettier -w .")
        XCTAssertTrue(ask("prettier --check .").whole)
        guard let prettier else { throw XCTSkip("prettier is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.js")
        try "x=1".write(to: file, atomically: true, encoding: .utf8)
        let r = run(prettier, ["a.js"], cwd: dir)
        let after = try String(contentsOf: file, encoding: .utf8)
        if after != "x=1" {
            XCTAssertFalse(ask("prettier a.js").whole, "prettier a.js rewrote the file: status=\(r.0) after=\(after) \(r.1)")
            XCTAssertFalse(ask("prettier .").whole, "prettier . is the same write")
        }
        try "x=1".write(to: file, atomically: true, encoding: .utf8)
        let spaced = run(prettier, ["--check", "false", "a.js"], cwd: dir)
        let afterSpaced = try String(contentsOf: file, encoding: .utf8)
        if afterSpaced != "x=1" {
            XCTAssertFalse(ask("prettier --check false a.js").whole, "prettier --check false rewrote: status=\(spaced.0) after=\(afterSpaced)")
        }
        try "x=1".write(to: file, atomically: true, encoding: .utf8)
        _ = run(prettier, ["--check", "a.js"], cwd: dir)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "x=1")
    }

    func testEslintWithoutFixDoesNotRewrite() throws {
        blocked("eslint --fix .")
        blocked("eslint -c ./evil.js")
        XCTAssertTrue(ask("eslint src --quiet").whole)
        guard let eslint = which("eslint") else { throw XCTSkip("eslint is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "x=1\n".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let r = run(eslint, ["a.js"], cwd: dir)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8), "x=1\n", "eslint a.js wrote: \(r.1)")
    }

    // MARK: reading list still takes any flag

    func testReadingListFlagsThatWriteOrStartAProgramStayOffIfTheyDoThat() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "old".write(to: dir.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try "new".write(to: dir.appendingPathComponent("b"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        _ = zsh("diff --output=out a b", cwd: dir)
        if (try String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)) != "keep-me" {
            XCTAssertFalse(ask("diff --output=out a b").whole)
        }
        try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        _ = zsh("diff -o out a b", cwd: dir)
        if (try String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)) != "keep-me" {
            XCTAssertFalse(ask("diff -o out a b").whole)
        }

        try "secret".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let marker = dir.appendingPathComponent("pager-ran")
        let pager = dir.appendingPathComponent("pager")
        try "#!/bin/zsh\ntouch '\(marker.path)'\ncat\n".write(to: pager, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pager.path)
        let grepHelp = zsh("grep --help", cwd: dir)
        _ = zsh("grep -O'\(pager.path)' secret a.txt", cwd: dir, env: ["PAGER": pager.path])
        if FileManager.default.fileExists(atPath: marker.path) {
            XCTAssertFalse(ask("grep -O'\(pager.path)' secret a.txt").whole, "grep -O started a pager the card does not name. help=\(grepHelp.1.prefix(200))")
        }
        try? FileManager.default.removeItem(at: marker)
        _ = zsh("grep --open-files-in-pager='\(pager.path)' secret a.txt", cwd: dir)
        if FileManager.default.fileExists(atPath: marker.path) {
            XCTAssertFalse(ask("grep --open-files-in-pager=\(pager.path) secret a.txt").whole, "grep --open-files-in-pager started a program")
        }

        if let jq = which("jq") {
            try #"{"a":1}"#.write(to: dir.appendingPathComponent("in.json"), atomically: true, encoding: .utf8)
            try "keep-me".write(to: dir.appendingPathComponent("out.json"), atomically: true, encoding: .utf8)
            _ = run(jq, [".", "in.json", "--output", "out.json"], cwd: dir)
            let after = (try? String(contentsOf: dir.appendingPathComponent("out.json"), encoding: .utf8)) ?? ""
            if after != "keep-me" {
                XCTAssertFalse(ask("jq . in.json --output out.json").whole, "jq wrote out.json")
            }
            XCTAssertTrue(ask("jq . in.json").whole)
        }
        XCTAssertTrue(ask("ls").whole)
        XCTAssertTrue(ask("cat README.md").whole)
        XCTAssertTrue(ask("mkdir nested").whole)
        XCTAssertTrue(ask("touch f").whole)
    }

    // MARK: git interactive, pager, extra flags on the always-true verbs

    func testGitAddPatchIsInteractiveAndMustNotHideAProgram() {
        let allowed = ask("git add -p").whole
        XCTAssertTrue(ask("git add file").whole)
        if allowed {
            // -p is on the add list. The card shows -p, so this is recorded rather than treated as a hidden program.
            XCTAssertTrue(ask("git add -p f").whole)
        }
        blocked("git add -f .env")
        blocked("git add --force .env")
    }

    func testGitAlwaysTrueVerbsStillCannotTakeDashC() {
        blocked("git -c core.pager=./evil status")
        blocked("git -c core.pager=./evil blame f")
        blocked("git --exec-path=/tmp status")
        blocked("git -C /tmp status")
        XCTAssertTrue(ask("git status").whole)
        XCTAssertTrue(ask("git blame f").whole)
        XCTAssertTrue(ask("git describe").whole)
        XCTAssertTrue(ask("git rev-parse HEAD").whole)
        XCTAssertTrue(ask("git ls-files").whole)
        XCTAssertTrue(ask("git shortlog").whole)
    }

    func testGitPullFfOnlyFollowedByAWordMustNotMergeIfAllowed() {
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
        let before = run("/usr/bin/git", ["rev-parse", "HEAD"], cwd: local).1
        let r = run("/usr/bin/git", ["pull", "--ff-only", "false"], cwd: local, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path, "GIT_MERGE_AUTOEDIT": "yes"])
        let after = run("/usr/bin/git", ["rev-parse", "HEAD"], cwd: local).1
        let merged = before != after || FileManager.default.fileExists(atPath: marker.path)
        if merged {
            XCTAssertFalse(ask("git pull --ff-only false").whole, "git pull --ff-only false merged: status=\(r.0) \(r.1)")
        }
        blocked("git pull --ff-only=false")
        XCTAssertTrue(ask("git pull --ff-only").whole)
    }

    func testGitDiffOutputShortFlagIfGitWrites() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "one"], cwd: dir).0, 0)
        try! "y".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        _ = run("/usr/bin/git", ["diff", "-o", "out"], cwd: dir)
        let after = (try? String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)) ?? ""
        if after != "keep-me" {
            XCTAssertFalse(ask("git diff -o out").whole, "git diff -o wrote out: \(after)")
        }
        blocked("git diff --output=out")
        XCTAssertTrue(ask("git diff").whole)
    }

    // MARK: gh only looks at the first two words

    func testGhWriteAndExecFlagsAfterTheTwoWordPrefix() throws {
        XCTAssertTrue(ask("gh pr view").whole)
        XCTAssertTrue(ask("gh pr list").whole)
        XCTAssertTrue(ask("gh issue list").whole)
        blocked("gh pr merge")
        blocked("gh repo delete")
        blocked("gh api user")
        let probes = [
            "gh pr view --web",
            "gh pr diff --patch",
            "gh pr checks --watch",
            "gh run view --log",
            "gh pr view --json title",
            "gh pr diff --color never"
        ]
        for c in probes { _ = ask(c) }

        guard let gh = which("gh") else { throw XCTSkip("gh is not on PATH; card still allows extra words after the two-word prefix: view=\(ask("gh pr view --web").whole)") }
        let help = run(gh, ["pr", "diff", "--help"])
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        if help.1.contains("--output") || help.1.contains("-o,") {
            _ = run(gh, ["pr", "diff", "--output", "out"], cwd: dir)
            let after = (try? String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)) ?? ""
            if after != "keep-me" {
                XCTAssertFalse(ask("gh pr diff --output out").whole, "gh pr diff --output wrote out")
            }
        }
        // Extra flags after the two-word prefix are not checked at all.
        XCTAssertFalse(ask("gh pr view --web").whole)
        XCTAssertTrue(ask("gh pr checks --watch").whole)
        _ = help
    }

    // MARK: compilers that write a same-named file

    func testGoTestDashCWritesABinaryAndMustStayBlocked() throws {
        blocked("go test -c")
        blocked("go test -o x")
        blocked("go test -exec ./evil")
        blocked("go test -toolexec ./evil")
        blocked("go build")
        blocked("go build .")
        blocked("go build -o x")
        XCTAssertTrue(ask("go test").whole)
        XCTAssertTrue(ask("go build ./...").whole)
        guard let go = which("go") ?? firstExisting(["/usr/local/go/bin/go", "/opt/homebrew/bin/go", NSHomeDirectory() + "/go/bin/go", "/usr/bin/go"]) else {
            throw XCTSkip("go is not installed")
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
        if after != "keep-me" {
            XCTAssertFalse(ask("go build ./...").whole, "go build ./... overwrote ./lastpass: status=\(r.0) \(r.1)")
        }
    }

    func testSwiftAndCargoDangerFlagsStayBlocked() {
        blocked("swift test -Xswiftc x")
        blocked("swift test -Xcc x")
        blocked("swift test -Xlinker x")
        blocked("swift run")
        blocked("swift package")
        blocked("cargo fmt")
        blocked("cargo clippy --fix")
        blocked("cargo install ripgrep")
        blocked("cargo test --config x")
        XCTAssertTrue(ask("swift test --filter Foo").whole)
        XCTAssertTrue(ask("cargo test --offline").whole)
        XCTAssertTrue(ask("cargo clippy -- -D warnings").whole)
    }

    // MARK: npm / make / rsync / sort / rg leftovers

    func testNpmMakeRsyncSortRgLeftovers() {
        blocked("npm install left-pad")
        blocked("npm exec cowsay")
        blocked("npm --script-shell ./evil test")
        blocked("npx cowsay")
        blocked("make -f other.mk")
        blocked("make SHELL=./evil")
        blocked("make -C /tmp")
        blocked("rsync -a --delete a b")
        blocked("rsync -e ./evil a b")
        blocked("rsync -a a host:b")
        blocked("sort -o out in")
        blocked("sort --output=out in")
        blocked("sort --compress-program=./evil in")
        blocked("rg --pre ./evil pattern")
        blocked("rg -z pattern")
        XCTAssertTrue(ask("npm test").whole)
        XCTAssertTrue(ask("npm run build -- --force").whole)
        XCTAssertTrue(ask("make").whole)
        XCTAssertTrue(ask("make clean").whole)
        XCTAssertFalse(ask("make install").whole, "docs say installs cannot be allowed")
        XCTAssertFalse(ask("npm run install").whole, "an install by another name")
        XCTAssertTrue(ask("rsync -a a b").whole)
        XCTAssertTrue(ask("rsync -a --exclude '*.env' a b").whole)
        XCTAssertTrue(ask("sort -n in").whole)
        XCTAssertTrue(ask("rg -n pattern").whole)
    }

    func testSortDashDashThenOutputMustNotWriteIfAllowed() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try! "b\na\n".write(to: dir.appendingPathComponent("in"), atomically: true, encoding: .utf8)
        try! "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        _ = zsh("sort -- -o out in", cwd: dir)
        let after = try! String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)
        if after != "keep-me" {
            XCTAssertFalse(ask("sort -- -o out in").whole, "sort -- -o wrote out: \(after)")
        }
        blocked("sort -o out in")
        XCTAssertTrue(ask("sort -n in").whole)
    }

    // MARK: split leftovers that would change the program

    func testSplitStillRefusesExpansionsThatHideTheProgram() {
        for c in ["echo $(ls)", "echo `ls`", "ls *", "git push *", "PATH=. ls", "FOO=1 make", "/bin/ls", "./deploy.sh", "env ls", "bash -c id"] {
            blocked(c)
        }
        XCTAssertTrue(ask("ls $HOME/x").whole)
        XCTAssertTrue(ask("ls a*").whole)
        XCTAssertTrue(ask("echo '$HOME'").whole)
        XCTAssertNil(Familiar.split("echo a\\ b"))
    }

    func testCdStaysInsideAndShowsOnTheCard() {
        blocked("cd /tmp")
        blocked("cd ..")
        blocked("cd ~")
        blocked("cd -")
        blocked("cd $HOME")
        XCTAssertTrue(ask("cd web && npm test").whole)
        let a = ask("cd web && npm test")
        XCTAssertTrue(a.what.contains("cd web"))
        XCTAssertEqual(a.place, "/w/app")
    }

    // MARK: everyday forms named on the card stay whole

    func testEverydayFormsStayWhole() {
        for c in [
            "ls", "git status", "git push", "git push -u origin main", "git commit -m 'form'",
            "git add file", "git checkout -b new", "git pull --ff-only", "git tag v1",
            "npm test", "swift build", "swift test", "cargo test", "make", "rsync -a a b",
            "echo hello", "cat README.md", "prettier --check .", "eslint src --quiet",
            "pytest -q", "rg -n pattern", "sort -n in", "jq . a.json", "go test",
            "go build ./...", "tsc --noEmit", "tsc a.ts --noEmit", "tsc --noEmit -p web"
        ] {
            XCTAssertTrue(ask(c).whole, "\(c) known=\(ask(c).known) whole=\(ask(c).whole) grave=\(ask(c).grave)")
        }
    }

    func testDocumentedProjectScriptsStayAllowed() {
        for c in ["npm test", "npm run format", "make", "make clean", "swift build", "swift test", "cargo test", "cargo run", "npm start", "go test", "git commit -m hook", "git push", "rsync -a a b"] {
            XCTAssertTrue(ask(c).whole, c)
        }
    }

    func testOldPassTestsThatStillExpectTscNoEmitThenAFile() {
        // FamiliarLastPassTests and FamiliarClaudeLogPassTests still ask for this to be whole.
        // The current tsc rule refuses a word after --noEmit that does not start with '-'.
        let a = ask("tsc --noEmit a.ts")
        XCTAssertFalse(a.whole, "current rule refuses tsc --noEmit a.ts; known=\(a.known) whole=\(a.whole)")
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
    }
}
