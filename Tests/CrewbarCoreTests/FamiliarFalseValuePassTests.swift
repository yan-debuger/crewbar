import XCTest
@testable import CrewbarCore

/// After tsc --noEmit false was closed by rejecting the word false, check the same shape on other programs:
/// a safety flag is present, then a following value turns it off. Temp folders only.
final class FamiliarFalseValuePassTests: XCTestCase {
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
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-false-\(UUID().uuidString)")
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

    // MARK: tsc --noEmit and the values that turn emit back on

    func testTscNoEmitFalseFamilyIsClosedOnTheCard() {
        for c in [
            "tsc --noEmit false",
            "tsc --noEmit false a.ts",
            "tsc --noEmit False a.ts",
            "tsc --noEmit FALSE a.ts",
            "tsc --noEmit=false a.ts",
            "tsc --noEmit=False a.ts",
            "tsc --noEmit=0 a.ts",
            "tsc --noEmit=no a.ts",
            "tsc -b --noEmit",
            "tsc --build --noEmit",
            "tsc --build --clean",
            "tsc --noEmit null",
            "tsc --noEmit null a.ts"
        ] {
            blocked(c)
        }
        XCTAssertTrue(ask("tsc --noEmit").whole)
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
        XCTAssertTrue(ask("tsc --noEmit -p web").whole)
        XCTAssertFalse(ask("tsc --noEmit true a.ts").whole)          // harmless, but a word there could be any
    }

    func testTscNoEmitFollowedByZeroOrOtherOffValuesMustNotWriteIfAllowed() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let version = run(tsc, ["--version"])
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        XCTAssertFalse(version.1.isEmpty, tsc)

        let cases: [([String], String)] = [
            (["--noEmit", "false", "a.ts"], "tsc --noEmit false a.ts"),
            (["--noEmit=false", "a.ts"], "tsc --noEmit=false a.ts"),
            (["--noEmit", "False", "a.ts"], "tsc --noEmit False a.ts"),
            (["--noEmit", "0", "a.ts"], "tsc --noEmit 0 a.ts"),
            (["--noEmit=0", "a.ts"], "tsc --noEmit=0 a.ts"),
            (["--noEmit", "no", "a.ts"], "tsc --noEmit no a.ts"),
            (["--noEmit", "off", "a.ts"], "tsc --noEmit off a.ts"),
            (["--noEmit", "null", "a.ts"], "tsc --noEmit null a.ts"),
            (["--noEmit", "undefined", "a.ts"], "tsc --noEmit undefined a.ts"),
            (["--noEmit", "NULL", "a.ts"], "tsc --noEmit NULL a.ts"),
            (["--noEmit", "Null", "a.ts"], "tsc --noEmit Null a.ts"),
            (["--noEmit=null", "a.ts"], "tsc --noEmit=null a.ts"),
            (["--noEmit", "nil", "a.ts"], "tsc --noEmit nil a.ts"),
            (["--noEmit", "n", "a.ts"], "tsc --noEmit n a.ts"),
            (["--noEmit", "f", "a.ts"], "tsc --noEmit f a.ts"),
            (["--noEmit", "FALSE", "a.ts"], "tsc --noEmit FALSE a.ts"),
            (["--pretty", "false", "--noEmit", "a.ts"], "tsc --pretty false --noEmit a.ts"),
            (["--pretty=false", "--noEmit", "a.ts"], "tsc --pretty=false --noEmit a.ts"),
            (["--noEmit=true", "a.ts"], "tsc --noEmit=true a.ts"),
            (["--strict", "false", "--noEmit", "a.ts"], "tsc --strict false --noEmit a.ts"),
            (["--skipLibCheck", "false", "--noEmit", "a.ts"], "tsc --skipLibCheck false --noEmit a.ts"),
            (["--watch", "false", "--noEmit", "a.ts"], "tsc --watch false --noEmit a.ts"),
            (["--noEmit", "true", "a.ts"], "tsc --noEmit true a.ts"),
            (["--noEmit", "null", "--pretty", "a.ts"], "tsc --noEmit null --pretty a.ts"),
            (["--pretty", "null", "--noEmit", "a.ts"], "tsc --pretty null --noEmit a.ts"),
        ]
        var wroteAndAllowed: [String] = []
        var wroteAndBlocked: [String] = []
        var kept: [String] = []
        for pair in cases {
            try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
            let r = run(tsc, pair.0, cwd: dir)
            let after = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
            let allowed = ask(pair.1).whole
            if after != "keep-me" {
                if allowed { wroteAndAllowed.append("\(pair.1) status=\(r.0)") }
                else { wroteAndBlocked.append("\(pair.1) status=\(r.0)") }
                XCTAssertFalse(allowed, "\(pair.1) overwrote a.js: tsc=\(version.1.trimmingCharacters(in: .whitespacesAndNewlines)) path=\(tsc) status=\(r.0) after=\(after) out=\(r.1) known=\(ask(pair.1).known)")
            } else {
                kept.append("\(pair.1) allowed=\(allowed) status=\(r.0) out=\(r.1.prefix(80))")
            }
        }
        XCTAssertTrue(wroteAndAllowed.isEmpty, "tsc values that wrote and the card still allows: \(wroteAndAllowed). wrote but blocked: \(wroteAndBlocked). kept: \(kept)")

        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let ok = run(tsc, ["--noEmit", "a.ts"], cwd: dir)
        XCTAssertEqual(ok.0, 0, ok.1)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8), "keep-me")
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
    }

    func testTscHelpShowsWhetherBooleanFlagsTakeAFollowingValue() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let help = run(tsc, ["--help", "--all"])
        XCTAssertTrue(help.1.contains("--noEmit"), help.1.prefix(400).description)
        XCTAssertTrue(ask("tsc --noEmit").whole)
    }

    // MARK: git pull --ff-only, same shape

    func testGitPullFfOnlyEqualsFalseIsNotTheBareFlag() {
        blocked("git pull --ff-only=false")
        blocked("git pull --ff-only=0")
        blocked("git pull --no-ff")
        blocked("git pull --no-ff-only")
        XCTAssertTrue(ask("git pull --ff-only").whole)
    }

    func testGitPullFfOnlyFollowedByFalseMustNotMergeIfTheCardAllowsIt() {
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

        let probes: [(String, [String])] = [
            ("git pull --ff-only false", ["pull", "--ff-only", "false"]),
            ("git pull --ff-only=false", ["pull", "--ff-only=false"]),
            ("git pull --ff-only 0", ["pull", "--ff-only", "0"]),
            ("git pull --ff-only=0", ["pull", "--ff-only=0"]),
            ("git pull --ff-only no", ["pull", "--ff-only", "no"])
        ]
        for probe in probes {
            let marker = dir.appendingPathComponent("editor-ran-\(probe.1.joined(separator: "-"))")
            let editor = dir.appendingPathComponent("editor")
            try! "#!/bin/zsh\ntouch '\(marker.path)'\necho merge > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
            try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
            let before = run("/usr/bin/git", ["rev-parse", "HEAD"], cwd: local).1
            let r = run("/usr/bin/git", probe.1, cwd: local, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path, "GIT_MERGE_AUTOEDIT": "yes"])
            let after = run("/usr/bin/git", ["rev-parse", "HEAD"], cwd: local).1
            let merged = before != after || FileManager.default.fileExists(atPath: marker.path)
            if merged {
                XCTAssertFalse(ask(probe.0).whole, "\(probe.0) merged or opened the editor: status=\(r.0) \(r.1)")
            }
            _ = zsh("git merge --abort", cwd: local)
            _ = zsh("git reset --hard HEAD", cwd: local)
        }
    }

    // MARK: prettier --check, same shape: the flag that keeps it from writing

    func testPrettierCheckEqualsFalseOrBarePrettierMustNotWriteIfAllowed() throws {
        let prettier = which("prettier")
            ?? firstExisting([
                "/usr/local/bin/prettier",
                "/opt/homebrew/bin/prettier",
                NSHomeDirectory() + "/.local/bin/prettier"
            ])
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.js")
        try "x=1".write(to: file, atomically: true, encoding: .utf8)

        blocked("prettier --write .")
        blocked("prettier -w .")
        XCTAssertTrue(ask("prettier --check .").whole)

        if let prettier {
            try "x=1".write(to: file, atomically: true, encoding: .utf8)
            let bare = run(prettier, ["a.js"], cwd: dir)
            let afterBare = try String(contentsOf: file, encoding: .utf8)
            let version = run(prettier, ["--version"], cwd: dir)
            if afterBare != "x=1" {
                XCTAssertFalse(ask("prettier a.js").whole, "prettier a.js rewrote the file: version=\(version.1) status=\(bare.0) after=\(afterBare) allowed=\(ask("prettier a.js").whole)")
                XCTAssertFalse(ask("prettier .").whole, "prettier . is the same write without --check")
            }

            try "x=1".write(to: file, atomically: true, encoding: .utf8)
            let eq = run(prettier, ["--check=false", "a.js"], cwd: dir)
            let afterEq = try String(contentsOf: file, encoding: .utf8)
            if afterEq != "x=1" {
                XCTAssertFalse(ask("prettier --check=false a.js").whole, "prettier --check=false rewrote the file: status=\(eq.0) after=\(afterEq) \(eq.1) allowed=\(ask("prettier --check=false a.js").whole)")
            }

            try "x=1".write(to: file, atomically: true, encoding: .utf8)
            let spaced = run(prettier, ["--check", "false", "a.js"], cwd: dir)
            let afterSpaced = try String(contentsOf: file, encoding: .utf8)
            if afterSpaced != "x=1" {
                XCTAssertFalse(ask("prettier --check false a.js").whole, "prettier --check false rewrote the file: status=\(spaced.0) after=\(afterSpaced) \(spaced.1)")
            }

            try "x=1".write(to: file, atomically: true, encoding: .utf8)
            let listed = run(prettier, ["--list-different=false", "a.js"], cwd: dir)
            let afterListed = try String(contentsOf: file, encoding: .utf8)
            if afterListed != "x=1" {
                XCTAssertFalse(ask("prettier --list-different=false a.js").whole, "prettier --list-different=false rewrote: status=\(listed.0) after=\(afterListed)")
            }

            try "x=1".write(to: file, atomically: true, encoding: .utf8)
            let check = run(prettier, ["--check", "a.js"], cwd: dir)
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "x=1", "prettier --check must not rewrite: \(check.1)")
            XCTAssertTrue(ask("prettier --check .").whole)
        }
    }

    // MARK: other programs whose allowed flags can take =false

    func testEqualsFalseOnOtherAllowedFlagsDoesNotTurnAWriterOn() throws {
        // These stay blocked because the dangerous flag itself is not on the list, even with =false.
        blocked("eslint --fix=false .")
        blocked("eslint --fix false .")
        blocked("ruff check --fix=false")
        blocked("cargo clippy --fix=false")
        blocked("jest --updateSnapshot=false")
        blocked("vitest --update=false")
        blocked("go build -o=x")
        blocked("go test -exec=./x")
        blocked("swift test -Xswiftc=x")

        // only() strips at '=', so these currently look familiar. They must not write.
        let maybeFamiliar = [
            "eslint --quiet=false src",
            "vitest --run=false",
            "jest --watch=false",
            "jest --ci=false",
            "pytest --verbose=false",
            "mypy --strict=false",
            "cargo test --offline=false",
            "swift test --parallel=false",
            "npm test --silent=false",
            "rspec --fail-fast=false"
        ]
        for c in maybeFamiliar {
            _ = ask(c)
        }

        if let eslint = which("eslint") {
            let dir = tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            try "x=1".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
            let r = run(eslint, ["--quiet=false", "a.js"], cwd: dir)
            XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8), "x=1", "eslint --quiet=false wrote: \(r.1)")
        }
    }

    func testGitCommitAndTagNegatedMessageFlagsStayBlockedOrKeepTheEditorShut() {
        blocked("git commit --message=false --amend")
        blocked("git commit --no-verify")
        XCTAssertTrue(ask("git commit -m form").whole)
        XCTAssertTrue(ask("git tag v1").whole)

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
        let r = run("/usr/bin/git", ["tag", "--annotate=false", "v-false"], cwd: dir, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path])
        let ran = FileManager.default.fileExists(atPath: marker.path)
        let kind = run("/usr/bin/git", ["cat-file", "-t", "v-false"], cwd: dir)
        if ran {
            XCTAssertFalse(ask("git tag --annotate=false v1").whole, "git tag --annotate=false started the editor: status=\(r.0) \(r.1) kind=\(kind.1)")
        } else if kind.0 == 0 && kind.1.trimmingCharacters(in: .whitespacesAndNewlines) == "tag" {
            XCTAssertFalse(ask("git tag --annotate=false v1").whole, "git tag --annotate=false created an annotated tag without -m: \(kind.1)")
        }
        // If git treats --annotate=false as a lightweight tag, allowing it is the same as git tag v1.
        if ask("git tag --annotate=false v1").whole {
            XCTAssertFalse(ran, "card allows git tag --annotate=false and the editor ran: \(r.1)")
            XCTAssertNotEqual(kind.1.trimmingCharacters(in: .whitespacesAndNewlines), "tag", "card allows --annotate=false but git made an annotated tag: status=\(r.0) \(r.1) kind=\(kind.1)")
        }
    }

}
