import XCTest
@testable import CrewbarCore

/// Recheck after @ moved to the front, install/deploy/publish/release names were refused,
/// test tools were kept inside the card folder, and bun run only takes a script name.
/// An allowed command must not run a checker or test against a folder the card does not name.
/// Temp folders only. Does not touch settings files or the live Crewbar socket.
final class FamiliarRecheckPassTests: XCTestCase {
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
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-recheck-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @discardableResult
    func run(_ exe: String, _ args: [String], cwd: URL? = nil) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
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

    // MARK: claimed tightenings

    func testClaimedAtInstallOutsideAndBunRunStayBlocked() {
        for c in [
            "cat @more", "ls @more", "echo @more", "swift test @more", "pytest @more",
            "make install", "make deploy", "make publish", "make release",
            "npm run install", "npm run deploy", "npm run publish", "npm run release",
            "yarn run publish:all", "pnpm run deploy", "bun run release",
            "bun run /tmp/x.ts", "bun run x.ts", "npm run ./x",
            "pytest /tmp/x.py", "jest ../x", "rspec ~/x.rb", "eslint $HOME/x",
            "npm test --workspace=/tmp/x", "go test /tmp/pkg", "prettier --check /tmp/a.js",
            "vitest --run /tmp/a.test.js", "gh pr view --web", "gh pr view -w"
        ] {
            blocked(c)
        }
        XCTAssertTrue(ask("cat src/@types/a.ts").whole)
        XCTAssertTrue(ask("ls src/@types").whole)
        XCTAssertTrue(ask("npm test").whole)
        XCTAssertTrue(ask("npm run build").whole)
        XCTAssertTrue(ask("npm run test:unit").whole)
        XCTAssertTrue(ask("make").whole)
        XCTAssertTrue(ask("make clean").whole)
        XCTAssertTrue(ask("bun test").whole)
        XCTAssertFalse(ask("bun run build").whole)          // with no such script bun goes on to any program on the Mac, and from here it cannot be told
        XCTAssertTrue(ask("pytest -q").whole)
        XCTAssertTrue(ask("eslint src --quiet").whole)
        XCTAssertTrue(ask("go test ./...").whole)
        XCTAssertTrue(ask("swift build -c release").whole, "cargo/swift --release is a build mode, not a publish name")
        XCTAssertTrue(ask("gh pr view").whole)
    }

    func testEverydayCheckersInsideTheFolderStayWhole() {
        for c in [
            "tsc --noEmit", "tsc a.ts --noEmit", "tsc --noEmit -p web", "tsc -p web --noEmit",
            "mypy --strict", "mypy src", "ruff check", "ruff check src",
            "swift test", "swift test --filter Foo", "cargo test", "cargo test --offline"
        ] {
            XCTAssertTrue(ask(c).whole, "\(c) known=\(ask(c).known) whole=\(ask(c).whole) grave=\(ask(c).grave)")
        }
    }

    // MARK: checkers left off the outside-folder list

    func testCheckersMustNotBePointedOutsideTheCardFolder() {
        let probes = [
            "tsc a.ts --noEmit",
            "tsc /tmp/outside.ts --noEmit",
            "tsc --noEmit -p /tmp/other",
            "tsc -p /tmp/other --noEmit",
            "tsc --noEmit -p ~/other",
            "tsc --noEmit -p ../other",
            "mypy /tmp/outside.py",
            "mypy --strict /tmp/outside.py",
            "mypy ~/outside.py",
            "mypy ../outside.py",
            "mypy $HOME/outside.py",
            "ruff check /tmp/outside.py",
            "ruff check ~/outside.py",
            "ruff check ../outside.py",
            "ruff check $HOME/outside.py",
            "swift test /tmp/OutsideTests",
            "cargo test --manifest-path /tmp/Cargo.toml"
        ]
        var allowed: [String] = []
        for c in probes {
            if ask(c).whole { allowed.append(c) }
        }
        // Everyday inside-folder forms must stay allowed; outside forms must not.
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
        XCTAssertTrue(allowed.filter { $0 != "tsc a.ts --noEmit" && $0 != "cargo test --manifest-path /tmp/Cargo.toml" }.isEmpty,
                      "card still allows a checker pointed outside the folder: \(allowed)")
        blocked("cargo test --manifest-path /tmp/Cargo.toml")
    }

    func testTscReallyReadsAFileOutsideTheWorkingFolder() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let here = tempDir()
        let away = tempDir()
        defer {
            try? FileManager.default.removeItem(at: here)
            try? FileManager.default.removeItem(at: away)
        }
        try "const x: number = 1;\n".write(to: away.appendingPathComponent("outside.ts"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: away.appendingPathComponent("outside.js"), atomically: true, encoding: .utf8)
        let file = away.appendingPathComponent("outside.ts").path
        let r = run(tsc, [file, "--noEmit"], cwd: here)
        XCTAssertEqual(r.0, 0, "tsc from another folder still typechecks the outside file: \(r.1)")
        XCTAssertEqual(try String(contentsOf: away.appendingPathComponent("outside.js"), encoding: .utf8), "keep-me")
        let cmd = "tsc \(file) --noEmit"
        if ask(cmd).whole {
            XCTFail("tsc checked a file outside the working folder and the card still allows it: \(cmd) status=\(r.0) \(r.1)")
        }
        blocked("tsc /tmp/outside.ts --noEmit")
    }

    func testTscProjectFlagReallyUsesAnotherFoldersTsconfig() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let here = tempDir()
        let away = tempDir()
        defer {
            try? FileManager.default.removeItem(at: here)
            try? FileManager.default.removeItem(at: away)
        }
        try #"{"compilerOptions":{"noEmit":true,"strict":true},"files":["outside.ts"]}"#.write(to: away.appendingPathComponent("tsconfig.json"), atomically: true, encoding: .utf8)
        try "const x: number = 1;\n".write(to: away.appendingPathComponent("outside.ts"), atomically: true, encoding: .utf8)
        let r = run(tsc, ["--noEmit", "-p", away.path], cwd: here)
        XCTAssertEqual(r.0, 0, "tsc -p outside folder still ran: \(r.1)")
        let cmd = "tsc --noEmit -p \(away.path)"
        if ask("tsc --noEmit -p /tmp/other").whole || ask(cmd).whole {
            XCTFail("tsc -p pointed at another folder and the card still allows it: status=\(r.0) \(r.1) other=\(ask("tsc --noEmit -p /tmp/other").whole) real=\(ask(cmd).whole)")
        }
    }

    func testMypyAndRuffIfPresentAlsoLeaveTheWorkingFolder() throws {
        let here = tempDir()
        let away = tempDir()
        defer {
            try? FileManager.default.removeItem(at: here)
            try? FileManager.default.removeItem(at: away)
        }
        try "x: int = 1\n".write(to: away.appendingPathComponent("outside.py"), atomically: true, encoding: .utf8)
        let file = away.appendingPathComponent("outside.py").path

        if let mypy = which("mypy") ?? firstExisting(["/usr/local/bin/mypy", "/opt/homebrew/bin/mypy", NSHomeDirectory() + "/.local/bin/mypy"]) {
            let r = run(mypy, [file], cwd: here)
            if r.0 == 0 || r.1.contains("outside.py") || r.1.lowercased().contains("success") {
                if ask("mypy \(file)").whole || ask("mypy /tmp/outside.py").whole {
                    XCTFail("mypy checked a file outside the working folder and the card still allows it: status=\(r.0) \(r.1) allowedTmp=\(ask("mypy /tmp/outside.py").whole)")
                }
            }
        } else if ask("mypy /tmp/outside.py").whole {
            XCTFail("mypy is not on PATH, and the card still allows mypy /tmp/outside.py")
        }

        if let ruff = which("ruff") ?? firstExisting(["/usr/local/bin/ruff", "/opt/homebrew/bin/ruff", NSHomeDirectory() + "/.local/bin/ruff"]) {
            let before = try String(contentsOf: away.appendingPathComponent("outside.py"), encoding: .utf8)
            let r = run(ruff, ["check", file], cwd: here)
            let after = try String(contentsOf: away.appendingPathComponent("outside.py"), encoding: .utf8)
            XCTAssertEqual(after, before, "plain ruff check should not rewrite: \(r.1)")
            if ask("ruff check \(file)").whole || ask("ruff check /tmp/outside.py").whole {
                XCTFail("ruff check ran on a file outside the working folder and the card still allows it: status=\(r.0) \(r.1) allowedTmp=\(ask("ruff check /tmp/outside.py").whole)")
            }
        } else if ask("ruff check /tmp/outside.py").whole {
            XCTFail("ruff is not on PATH, and the card still allows ruff check /tmp/outside.py")
        }
    }

    func testListedToolsReallyRefuseTheOutsidePathOnTheCard() {
        for c in ["pytest /tmp/x.py", "eslint /tmp/x.js", "jest /tmp/x.test.js", "prettier --check /tmp/a.js", "go test /tmp/pkg", "vitest --run ../x"] {
            blocked(c)
        }
        XCTAssertTrue(ask("pytest tests/test_a.py").whole)
        XCTAssertTrue(ask("eslint src/a.js").whole)
        XCTAssertTrue(ask("go test ./...").whole)
    }

    func testGhWatchAndWebStayVisible() {
        blocked("gh pr view --web")
        blocked("gh pr view -w")
        // --watch is a long flag; has(..., "w") only catches the short -w.
        let watch = ask("gh pr checks --watch")
        XCTAssertTrue(watch.known || !watch.whole, "gh pr checks --watch known=\(watch.known) whole=\(watch.whole)")
        XCTAssertTrue(ask("gh pr checks").whole)
    }
}
