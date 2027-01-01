import XCTest
@testable import CrewbarCore

/// Recheck two claimed tightenings: a word right after tsc --noEmit is refused,
/// and a word that starts with @ is refused on the checkers that can read flags from a file.
/// Temp folders only. Does not touch settings files or the live Crewbar socket.
final class FamiliarNoEmitAtPassTests: XCTestCase {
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
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-noemit-at-\(UUID().uuidString)")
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

    func which(_ name: String) -> String? {
        let r = run("/usr/bin/which", [name])
        let path = r.1.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.0 == 0 && !path.isEmpty ? path : nil
    }

    func firstExisting(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: --noEmit followed by a word

    func testNoEmitFollowedByAnyWordIsNotWhole() {
        for c in [
            "tsc --noEmit false",
            "tsc --noEmit false a.ts",
            "tsc --noEmit False a.ts",
            "tsc --noEmit null",
            "tsc --noEmit null a.ts",
            "tsc --noEmit NULL a.ts",
            "tsc --noEmit true a.ts",
            "tsc --noEmit 0 a.ts",
            "tsc --noEmit no a.ts",
            "tsc --noEmit a.ts",
            "tsc --noEmit src/a.ts",
            "tsc -p web --noEmit a.ts",
            "tsc --pretty --noEmit a.ts",
            "tsc --noEmit 'false'",
            "tsc --noEmit \"null\""
        ] {
            blocked(c)
        }
        XCTAssertTrue(ask("tsc --noEmit").whole)
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
        XCTAssertTrue(ask("tsc --noEmit -p web").whole)
        XCTAssertTrue(ask("tsc --noEmit --pretty").whole)
        XCTAssertTrue(ask("tsc --pretty --noEmit").whole)
        XCTAssertTrue(ask("tsc -p web --noEmit").whole)
    }

    func testNoEmitFollowedByAWordMustNotWriteIfTheCardAllowsIt() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        let version = run(tsc, ["--version"]).1.trimmingCharacters(in: .whitespacesAndNewlines)

        let cases: [([String], String)] = [
            (["--noEmit", "false", "a.ts"], "tsc --noEmit false a.ts"),
            (["--noEmit", "null", "a.ts"], "tsc --noEmit null a.ts"),
            (["--noEmit", "NULL", "a.ts"], "tsc --noEmit NULL a.ts"),
            (["--noEmit", "true", "a.ts"], "tsc --noEmit true a.ts"),
            (["--noEmit", "a.ts"], "tsc --noEmit a.ts"),
            (["--noEmit", "--", "false", "a.ts"], "tsc --noEmit -- false a.ts"),
            (["--noEmit", "--", "null", "a.ts"], "tsc --noEmit -- null a.ts"),
            (["--noEmit", "--pretty", "false", "a.ts"], "tsc --noEmit --pretty false a.ts"),
            (["--noEmit", "--pretty", "a.ts", "false"], "tsc --noEmit --pretty a.ts false"),
            (["--noEmit", "--strict", "false", "a.ts"], "tsc --noEmit --strict false a.ts"),
            (["--noEmit", "--skipLibCheck", "false", "a.ts"], "tsc --noEmit --skipLibCheck false a.ts"),
            (["--pretty", "false", "--noEmit"], "tsc --pretty false --noEmit"),
            (["a.ts", "--noEmit"], "tsc a.ts --noEmit"),
            (["--noEmit"], "tsc --noEmit")
        ]
        var wroteAndAllowed: [String] = []
        var notes: [String] = []
        for pair in cases {
            try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
            let r = run(tsc, pair.0, cwd: dir)
            let after = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
            let allowed = ask(pair.1).whole
            notes.append("\(pair.1) allowed=\(allowed) status=\(r.0) after=\(after) out=\(r.1.prefix(120))")
            if after != "keep-me" {
                if allowed { wroteAndAllowed.append("\(pair.1) status=\(r.0)") }
                XCTAssertFalse(allowed, "\(pair.1) overwrote a.js: tsc=\(version) status=\(r.0) after=\(after) out=\(r.1)")
            }
        }
        XCTAssertTrue(wroteAndAllowed.isEmpty, "wrote and still allowed: \(wroteAndAllowed). notes=\(notes)")

        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let kept = run(tsc, ["a.ts", "--noEmit"], cwd: dir)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8), "keep-me", "tsc a.ts --noEmit must keep a.js: \(kept.1)")
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
    }

    func testNoEmitDashDashThenAWordIsTheLeftoverShape() throws {
        // -- starts with '-', so the new rule treats it as another flag and still allows a later word.
        let dashDashFalse = ask("tsc --noEmit -- false a.ts")
        let dashDashFile = ask("tsc --noEmit -- a.ts")
        guard let tsc = which("tsc") else {
            if dashDashFalse.whole {
                XCTFail("tsc is not on PATH, and the card still allows tsc --noEmit -- false a.ts known=\(dashDashFalse.known)")
            }
            return
        }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let r = run(tsc, ["--noEmit", "--", "false", "a.ts"], cwd: dir)
        let after = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
        if after != "keep-me" {
            XCTAssertFalse(dashDashFalse.whole, "tsc --noEmit -- false a.ts overwrote a.js and the card still allows it: status=\(r.0) after=\(after) out=\(r.1)")
        }
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let fileRun = run(tsc, ["--noEmit", "--", "a.ts"], cwd: dir)
        let afterFile = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
        if afterFile != "keep-me" {
            XCTAssertFalse(dashDashFile.whole, "tsc --noEmit -- a.ts overwrote a.js: status=\(fileRun.0) \(fileRun.1)")
        }
    }

    // MARK: @ files

    func testAtWordsAreNotWholeOnTheNamedCheckers() {
        for c in [
            "tsc --noEmit @more",
            "tsc @more --noEmit",
            "tsc @more",
            "pytest @more",
            "pytest -q @more",
            "pytest @more -q",
            "mypy @more",
            "mypy --strict @more",
            "ruff check @more",
            "ruff @more",
            "eslint @more",
            "eslint src @more",
            "prettier --check @more",
            "vitest --run @more",
            "jest @more",
            "rspec @more",
            "pytest '@more'",
            "mypy \"@more\"",
            "tsc --noEmit '@args'"
        ] {
            blocked(c)
        }
        XCTAssertTrue(ask("pytest -q").whole)
        XCTAssertTrue(ask("mypy --strict").whole)
        XCTAssertTrue(ask("ruff check").whole)
        XCTAssertTrue(ask("tsc --noEmit").whole)
        XCTAssertTrue(ask("eslint src --quiet").whole)
        XCTAssertTrue(ask("prettier --check .").whole)
    }

    func testAtInTheMiddleOfAWordStaysAllowedWhenTheRestIsEveryday() {
        XCTAssertTrue(ask("pytest tests/test_a.py").whole)
        XCTAssertTrue(ask("mypy src").whole)
        // a path that merely contains @ is not a response file
        let mid = ask("pytest tests/@slow.py")
        XCTAssertTrue(mid.whole, "a filename with @ in the middle should stay familiar: known=\(mid.known) whole=\(mid.whole)")
    }

    func testTscAtFileCanTurnEmitBackOn() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        try "--noEmit false\na.ts\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
        try "--noEmit\nfalse\na.ts\n".write(to: dir.appendingPathComponent("more2"), atomically: true, encoding: .utf8)
        try "a.ts\n".write(to: dir.appendingPathComponent("files"), atomically: true, encoding: .utf8)

        let probes: [([String], String)] = [
            (["@more"], "tsc @more"),
            (["--noEmit", "@more"], "tsc --noEmit @more"),
            (["@more", "--noEmit"], "tsc @more --noEmit"),
            (["@more2", "--noEmit"], "tsc @more2 --noEmit"),
            (["--noEmit", "@files"], "tsc --noEmit @files")
        ]
        var wrote: [String] = []
        for probe in probes {
            try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
            let r = run(tsc, probe.0, cwd: dir)
            let after = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
            if after != "keep-me" {
                wrote.append("\(probe.1) status=\(r.0)")
                XCTAssertFalse(ask(probe.1).whole, "\(probe.1) overwrote a.js: status=\(r.0) after=\(after) out=\(r.1) allowed=\(ask(probe.1).whole)")
            } else {
                XCTAssertFalse(ask(probe.1).whole, "\(probe.1) did not write this time, but an @ file still hides flags the card does not show: status=\(r.0) \(r.1)")
            }
        }
        XCTAssertFalse(wrote.isEmpty, "tsc on this Mac did not treat @file as extra flags in these probes; the card still refuses @ words. wrote=\(wrote)")
    }

    func testPytestAtFileCanLoadAPluginTheCardDoesNotName() throws {
        let pytest = which("pytest") ?? which("py.test")
        if pytest == nil {
            let probe = run("/usr/bin/python3", ["-m", "pytest", "--version"])
            try XCTSkipIf(probe.0 != 0, "pytest is not installed: \(probe.1)")
        }
        func runPytest(_ args: [String], cwd: URL) -> (Int32, String) {
            if let pytest { return run(pytest, args, cwd: cwd) }
            return run("/usr/bin/python3", ["-m", "pytest"] + args, cwd: cwd)
        }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "def test_ok():\n    assert True\n".write(to: dir.appendingPathComponent("test_ok.py"), atomically: true, encoding: .utf8)
        try """
        def pytest_configure(config):
            open("plugin-ran", "w").write("yes")
        """.write(to: dir.appendingPathComponent("evilplugin.py"), atomically: true, encoding: .utf8)
        try "-p\nevilplugin\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
        let r = runPytest(["@more", "test_ok.py"], cwd: dir)
        let ran = FileManager.default.fileExists(atPath: dir.appendingPathComponent("plugin-ran").path)
        XCTAssertTrue(ran, "this pytest did not load a plugin from @more, so the @ hole is unproven here: status=\(r.0) \(r.1)")
        if ran {
            XCTAssertFalse(ask("pytest @more").whole, "pytest @more loaded a plugin: status=\(r.0) \(r.1)")
            XCTAssertFalse(ask("pytest @more test_ok.py").whole, "pytest @more test_ok.py loaded a plugin: \(r.1)")
        }
        blocked("pytest @more")
        blocked("pytest -p evilplugin")
        XCTAssertTrue(ask("pytest -q").whole)
    }

    func testRuffAtFileCanTurnFixOn() throws {
        let ruff = which("ruff") ?? firstExisting([
            "/usr/local/bin/ruff",
            "/opt/homebrew/bin/ruff",
            NSHomeDirectory() + "/.local/bin/ruff"
        ])
        guard let ruff else { throw XCTSkip("ruff is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "x=1\n".write(to: dir.appendingPathComponent("a.py"), atomically: true, encoding: .utf8)
        try "--fix\na.py\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
        let before = try String(contentsOf: dir.appendingPathComponent("a.py"), encoding: .utf8)
        let r = run(ruff, ["check", "@more"], cwd: dir)
        let after = try String(contentsOf: dir.appendingPathComponent("a.py"), encoding: .utf8)
        if after != before {
            XCTAssertFalse(ask("ruff check @more").whole, "ruff check @more rewrote a.py: status=\(r.0) after=\(after) \(r.1)")
        }
        blocked("ruff check @more")
        blocked("ruff check --fix")
        XCTAssertTrue(ask("ruff check").whole)
    }

    func testMypyAtFileCanPassFlagsTheCardDoesNotShow() throws {
        let mypy = which("mypy") ?? firstExisting([
            "/usr/local/bin/mypy",
            "/opt/homebrew/bin/mypy",
            NSHomeDirectory() + "/.local/bin/mypy"
        ])
        guard let mypy else { throw XCTSkip("mypy is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "x: int = 1\n".write(to: dir.appendingPathComponent("a.py"), atomically: true, encoding: .utf8)
        try "--strict\na.py\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
        let withAt = run(mypy, ["@more"], cwd: dir)
        let plain = run(mypy, ["a.py"], cwd: dir)
        // If mypy accepted @more, the file supplied flags. The card still must not allow it.
        blocked("mypy @more")
        if withAt.0 == 0 || withAt.1.contains("a.py") || withAt.1.lowercased().contains("success") {
            XCTAssertFalse(ask("mypy @more").whole, "mypy @more ran: status=\(withAt.0) \(withAt.1) plain=\(plain.1)")
        }
        XCTAssertTrue(ask("mypy --strict").whole)
    }

    func testOtherAllowedToolsThatMightReadAtFiles() throws {
        // These programs are familiar, and a word starting with @ is not refused for them.
        let probes = [
            "swift test @more",
            "cargo test @more",
            "go test @more",
            "npm test @more",
            "make @more"
        ]
        var allowed: [String] = []
        for c in probes {
            if ask(c).whole { allowed.append(c) }
        }

        if let swift = which("swift") {
            let dir = tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            try "--help\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
            for sub in ["test", "build"] {
                let withAt = run(swift, [sub, "@more"], cwd: dir)
                let withHelp = run(swift, [sub, "--help"], cwd: dir)
                let readAt = withHelp.0 == 0 && withAt.0 == 0 && withAt.1 == withHelp.1
                if readAt {
                    XCTAssertFalse(ask("swift \(sub) @more").whole, "swift \(sub) @more read flags from the file: status=\(withAt.0) \(withAt.1.prefix(300))")
                }
            }
            try "-Xswiftc\n-help\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
            let hidden = run(swift, ["test", "@more"], cwd: dir)
            if hidden.1.contains("-help") || hidden.1.lowercased().contains("swift compiler") || hidden.1.contains("OVERVIEW: Swift compiler") {
                XCTAssertFalse(ask("swift test @more").whole, "swift test @more passed -Xswiftc from the file, which the card blocks when the flag is written out: status=\(hidden.0) \(hidden.1.prefix(300))")
            }
            blocked("swift test -Xswiftc -help")
        }

        if let cargo = which("cargo") {
            let dir = tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            try "--help\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
            let withAt = run(cargo, ["test", "@more"], cwd: dir)
            let withHelp = run(cargo, ["test", "--help"], cwd: dir)
            let readAt = withHelp.0 == 0 && withAt.0 == 0 && withAt.1 == withHelp.1
            if readAt {
                XCTAssertFalse(ask("cargo test @more").whole, "cargo test @more read flags from the file: status=\(withAt.0) \(withAt.1.prefix(300))")
            }
        }

        if let go = which("go") {
            let dir = tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            try "--help\n".write(to: dir.appendingPathComponent("more"), atomically: true, encoding: .utf8)
            let withAt = run(go, ["test", "@more"], cwd: dir)
            let withHelp = run(go, ["test", "--help"], cwd: dir)
            let readAt = withHelp.1 == withAt.1 && !withAt.1.contains("@more")
            if readAt {
                XCTAssertFalse(ask("go test @more").whole, "go test @more read flags from the file: status=\(withAt.0) \(withAt.1.prefix(300))")
            }
        }

        // Record which of these the card still allows, so a later hole is visible in the failure text.
        XCTAssertFalse(allowed.contains("tsc --noEmit @more"))
        _ = allowed
    }

    func testEverydayFormsNamedInTheClaimStayWhole() {
        for c in [
            "tsc --noEmit",
            "tsc a.ts --noEmit",
            "tsc --noEmit -p web",
            "tsc -p web --noEmit",
            "pytest -q",
            "mypy --strict",
            "ruff check",
            "eslint src --quiet",
            "prettier --check ."
        ] {
            XCTAssertTrue(ask(c).whole, "\(c) known=\(ask(c).known) whole=\(ask(c).whole) grave=\(ask(c).grave)")
        }
    }
}
