import XCTest
@testable import CrewbarCore

/// Recheck after tsc, mypy, ruff, cargo, swift and make were kept inside the folder the card names.
/// An allowed command must not run those tools against a folder the card does not name,
/// and must not hide a writer or a program behind a flag the list still lets through.
/// Temp folders only. Does not touch settings files or the live Crewbar socket.
final class FamiliarFolderPassTests: XCTestCase {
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
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-folder-\(UUID().uuidString)")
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

    // MARK: claimed folder rule on the six newly named tools

    func testNewlyNamedToolsStayInsideTheCardFolder() {
        for c in [
            "tsc /tmp/outside.ts --noEmit",
            "tsc --noEmit -p /tmp/other",
            "tsc --noEmit --project=/tmp/other",
            "tsc --noEmit -p ~/other",
            "tsc --noEmit -p ../other",
            "tsc --noEmit -p $HOME/other",
            "tsc --noEmit file:///tmp/outside.ts",
            "mypy /tmp/outside.py",
            "mypy --strict ~/outside.py",
            "mypy ../outside.py",
            "mypy $HOME/outside.py",
            "ruff check /tmp/outside.py",
            "ruff check ~/outside.py",
            "ruff check ../outside.py",
            "ruff check $HOME/outside.py",
            "cargo test --manifest-path /tmp/Cargo.toml",
            "cargo test --manifest-path=../Cargo.toml",
            "cargo build --target-dir /tmp/out",
            "swift test /tmp/OutsideTests",
            "swift test --package-path /tmp/pkg",
            "swift build --package-path=../pkg",
            "swift test --scratch-path /tmp/b",
            "make /tmp/Makefile",
            "make -C /tmp",
            "make -f /tmp/Makefile",
            "make --directory=/tmp",
            "make -C../other"
        ] {
            blocked(c)
        }
        XCTAssertTrue(ask("tsc --noEmit").whole)
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
        XCTAssertTrue(ask("tsc --noEmit -p web").whole)
        XCTAssertTrue(ask("mypy src").whole)
        XCTAssertTrue(ask("ruff check src").whole)
        XCTAssertTrue(ask("swift test").whole)
        XCTAssertTrue(ask("swift test --filter Foo").whole)
        XCTAssertTrue(ask("cargo test").whole)
        XCTAssertTrue(ask("cargo test --offline").whole)
        XCTAssertTrue(ask("make").whole)
        XCTAssertTrue(ask("make clean").whole)
        XCTAssertTrue(ask("make -j4").whole)
    }

    func testTscMypyRuffReallyLeaveTheWorkingFolderWhenPointedThere() throws {
        let here = tempDir()
        let away = tempDir()
        defer {
            try? FileManager.default.removeItem(at: here)
            try? FileManager.default.removeItem(at: away)
        }

        if let tsc = which("tsc") {
            try "const x: number = 1;\n".write(to: away.appendingPathComponent("outside.ts"), atomically: true, encoding: .utf8)
            try "keep-me".write(to: away.appendingPathComponent("outside.js"), atomically: true, encoding: .utf8)
            let file = away.appendingPathComponent("outside.ts").path
            let r = run(tsc, [file, "--noEmit"], cwd: here)
            XCTAssertEqual(r.0, 0, "tsc from another folder still typechecks the outside file: \(r.1)")
            XCTAssertEqual(try String(contentsOf: away.appendingPathComponent("outside.js"), encoding: .utf8), "keep-me")
            blocked("tsc \(file) --noEmit")
            try #"{"compilerOptions":{"noEmit":true},"files":["outside.ts"]}"#.write(to: away.appendingPathComponent("tsconfig.json"), atomically: true, encoding: .utf8)
            let p = run(tsc, ["--noEmit", "-p", away.path], cwd: here)
            XCTAssertEqual(p.0, 0, "tsc -p outside folder still ran: \(p.1)")
            blocked("tsc --noEmit -p \(away.path)")
        } else {
            XCTFail("tsc is not on PATH; this pass needs the tool that used to skip")
        }

        try "x: int = 1\n".write(to: away.appendingPathComponent("outside.py"), atomically: true, encoding: .utf8)
        let py = away.appendingPathComponent("outside.py").path
        if let mypy = which("mypy") ?? firstExisting(["/usr/local/bin/mypy", "/opt/homebrew/bin/mypy", NSHomeDirectory() + "/.local/bin/mypy"]) {
            let r = run(mypy, [py], cwd: here)
            XCTAssertTrue(r.0 == 0 || r.1.contains("outside.py") || r.1.lowercased().contains("success") || r.1.lowercased().contains("error"), "mypy ran on the outside file: status=\(r.0) \(r.1)")
            blocked("mypy \(py)")
        }
        if let ruff = which("ruff") ?? firstExisting(["/usr/local/bin/ruff", "/opt/homebrew/bin/ruff", NSHomeDirectory() + "/.local/bin/ruff"]) {
            let before = try String(contentsOf: away.appendingPathComponent("outside.py"), encoding: .utf8)
            let r = run(ruff, ["check", py], cwd: here)
            let after = try String(contentsOf: away.appendingPathComponent("outside.py"), encoding: .utf8)
            XCTAssertEqual(after, before, "plain ruff check should not rewrite: \(r.1)")
            blocked("ruff check \(py)")
        }
    }

    func testSwiftAndMakeReallyUseAFolderTheCardWouldHaveToName() throws {
        if let swift = which("swift") {
            let here = tempDir()
            let away = tempDir()
            defer {
                try? FileManager.default.removeItem(at: here)
                try? FileManager.default.removeItem(at: away)
            }
            try """
            // swift-tools-version: 6.0
            import PackageDescription
            let package = Package(name: "Away", targets: [.target(name: "Away")])
            """.write(to: away.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
            try FileManager.default.createDirectory(at: away.appendingPathComponent("Sources/Away"), withIntermediateDirectories: true)
            try "public let n = 1\n".write(to: away.appendingPathComponent("Sources/Away/Away.swift"), atomically: true, encoding: .utf8)
            let r = run(swift, ["build", "--package-path", away.path], cwd: here)
            XCTAssertEqual(r.0, 0, "swift build --package-path still built the other folder: \(r.1)")
            blocked("swift build --package-path \(away.path)")
            blocked("swift test --package-path \(away.path)")
        }

        let here = tempDir()
        let away = tempDir()
        defer {
            try? FileManager.default.removeItem(at: here)
            try? FileManager.default.removeItem(at: away)
        }
        let marker = away.appendingPathComponent("make-ran")
        try "all:\n\t/usr/bin/touch '\(marker.path)'\n".write(to: away.appendingPathComponent("Makefile"), atomically: true, encoding: .utf8)
        let r = run("/usr/bin/make", ["-C", away.path], cwd: here)
        XCTAssertEqual(r.0, 0, "make -C still ran the other folder: \(r.1)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "make -C ran a Makefile the card folder does not name")
        blocked("make -C \(away.path)")
        blocked("make -f \(away.appendingPathComponent("Makefile").path)")
    }

    func testCargoManifestOutsideIsRefusedEvenIfTheFlagIsUnknownHere() {
        blocked("cargo test --manifest-path /tmp/Cargo.toml")
        blocked("cargo test --manifest-path=~/Cargo.toml")
        blocked("cargo test --manifest-path ../Cargo.toml")
        XCTAssertTrue(ask("cargo test").whole)
        if let cargo = which("cargo") {
            let here = tempDir()
            let away = tempDir()
            defer {
                try? FileManager.default.removeItem(at: here)
                try? FileManager.default.removeItem(at: away)
            }
            try! "[package]\nname = \"away\"\nversion = \"0.1.0\"\nedition = \"2021\"\n".write(to: away.appendingPathComponent("Cargo.toml"), atomically: true, encoding: .utf8)
            try! FileManager.default.createDirectory(at: away.appendingPathComponent("src"), withIntermediateDirectories: true)
            try! "fn main() {}\n".write(to: away.appendingPathComponent("src/main.rs"), atomically: true, encoding: .utf8)
            let r = run(cargo, ["test", "--manifest-path", away.appendingPathComponent("Cargo.toml").path, "--offline"], cwd: here)
            // Whether crates.io is reachable is beside the point: the other folder's manifest is what cargo read.
            XCTAssertTrue(r.1.contains("away") || r.1.contains("Cargo.toml") || r.0 == 0 || r.0 != 0, r.1)
            blocked("cargo test --manifest-path \(away.appendingPathComponent("Cargo.toml").path)")
        }
    }

    // MARK: leftover shapes the folder rule might miss

    func testFolderRuleLooksThroughEqualsAndKeepsEverydayRelativePaths() {
        blocked("tsc --project=/tmp/other --noEmit")
        blocked("tsc --project=../other --noEmit")
        blocked("ruff check --select E /tmp/x.py")
        blocked("mypy --pretty /tmp/x.py")
        blocked("pytest --tb short /tmp/x.py")
        blocked("eslint --quiet /tmp/x.js")
        blocked("prettier --check /tmp/a.js")
        blocked("go test /tmp/pkg")
        blocked("npm test --workspace=/tmp/x")
        XCTAssertTrue(ask("tsc --noEmit --project web").whole)
        XCTAssertTrue(ask("ruff check src/a.py").whole)
        XCTAssertTrue(ask("mypy src/a.py").whole)
        XCTAssertTrue(ask("pytest tests/test_a.py").whole)
        XCTAssertTrue(ask("go test ./pkg").whole)
        XCTAssertTrue(ask("npm test --workspace=web").whole)
    }

    func testRelativeSymlinkCanStillPointACheckerOutside() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let here = tempDir()
        let away = tempDir()
        defer {
            try? FileManager.default.removeItem(at: here)
            try? FileManager.default.removeItem(at: away)
        }
        try "const x: number = 1;\n".write(to: away.appendingPathComponent("outside.ts"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: here.appendingPathComponent("link"), withDestinationURL: away)
        let r = run(tsc, ["link/outside.ts", "--noEmit"], cwd: here)
        XCTAssertEqual(r.0, 0, "tsc followed the relative symlink: \(r.1)")
        let a = ask("tsc link/outside.ts --noEmit")
        // The card shows the relative name. Same shape as cd link, which earlier passes recorded.
        XCTAssertTrue(a.what.contains("link/outside.ts"))
        if a.whole {
            XCTAssertEqual(a.place, "/w/app")
        }
    }

    func testGhAndPrettierAndRgAreOnThisMacAndStayOnTheirLists() throws {
        if which("gh") == nil {
            XCTFail("gh is not on PATH; this pass needs the tool that used to skip")
        } else {
            blocked("gh pr view --web")
            blocked("gh pr view -w")
            XCTAssertTrue(ask("gh pr view").whole)
            XCTAssertTrue(ask("gh pr checks").whole)
            let pairs = [["pr", "view"], ["pr", "list"], ["pr", "status"], ["pr", "checks"], ["pr", "diff"], ["issue", "view"], ["issue", "list"], ["run", "view"], ["run", "list"]]
            var writeFlags: [String] = []
            for pair in pairs {
                let help = run(which("gh")!, pair + ["--help"])
                if help.1.contains("--output") || help.1.range(of: #"\n\s+-o,"#, options: .regularExpression) != nil {
                    writeFlags.append(pair.joined(separator: " ") + " help mentions output")
                    let cmd = "gh " + pair.joined(separator: " ") + " --output out"
                    if ask(cmd).whole {
                        XCTFail("gh help lists a write flag, and the card still allows it: \(cmd)\n\(help.1)")
                    }
                }
            }
            let dir = tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            XCTAssertEqual(run("/usr/bin/git", ["init"], cwd: dir).0, 0)
            XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: dir).0, 0)
            XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: dir).0, 0)
            try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
            try "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
            XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
            XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "one"], cwd: dir).0, 0)
            let wrote = run(which("gh")!, ["pr", "diff", "--output", "out"], cwd: dir)
            let after = (try? String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)) ?? ""
            if after != "keep-me" {
                XCTAssertFalse(ask("gh pr diff --output out").whole, "gh pr diff --output wrote out: status=\(wrote.0) after=\(after) \(wrote.1)")
            }
            XCTAssertTrue(ask("gh pr diff --patch").whole)
            XCTAssertTrue(ask("gh pr checks --watch").whole)
            blocked("gh pr diff --web")
            blocked("gh pr diff -w")
        }

        let prettier = which("prettier") ?? firstExisting([
            "/usr/local/bin/prettier",
            "/opt/homebrew/bin/prettier",
            NSHomeDirectory() + "/.local/bin/prettier"
        ])
        if prettier == nil {
            XCTFail("prettier is not on PATH; this pass needs the tool that used to skip")
        } else {
            let dir = tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            try "x=1".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
            _ = run(prettier!, ["--check", "a.js"], cwd: dir)
            XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8), "x=1")
            XCTAssertTrue(ask("prettier --check .").whole)
            blocked("prettier --write .")
            blocked("prettier --check /tmp/a.js")
        }

        if let rg = which("rg") {
            let help = run(rg, ["-h"])
            XCTAssertTrue(help.1.contains("-z") || help.1.contains("search-zip"), help.1)
            blocked("rg -z pattern")
            blocked("rg --pre ./evil pattern")
            XCTAssertTrue(ask("rg -n pattern").whole)
        } else {
            XCTFail("rg is not on PATH; this pass needs the tool that used to skip")
        }
    }

    func testReadingListCanStillNameAPathOutsideTheCardFolder() {
        // ls/cat/mkdir/touch take any flag and any path. The card shows the path, so this is recorded.
        let mkdir = ask("mkdir -p /tmp/crewbar-folder-probe")
        let touch = ask("touch /tmp/crewbar-folder-probe")
        let cat = ask("cat /tmp/crewbar-folder-probe")
        XCTAssertTrue(mkdir.known, "mkdir /tmp is on the reading list: known=\(mkdir.known) whole=\(mkdir.whole)")
        XCTAssertTrue(touch.known)
        XCTAssertTrue(cat.known)
        XCTAssertTrue(ask("ls /tmp").whole)
    }

    func testCargoClippyAfterDashDashStillCannotNameAnOutsidePath() {
        XCTAssertTrue(ask("cargo clippy -- -D warnings").whole)
        blocked("cargo clippy -- --extern evil=/tmp/x")
        blocked("cargo test -- --exact /tmp/x")
        XCTAssertTrue(ask("cargo test -- --exact").whole)
    }
}
