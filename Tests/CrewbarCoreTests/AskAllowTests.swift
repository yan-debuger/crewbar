import XCTest
@testable import CrewbarCore

/// Tries to get a Hold-to-Allow card for a command that does more than the card shows.
/// Settings files and the live Crewbar socket are left alone.
final class AskAllowTests: XCTestCase {
    func payload(_ command: String, extra: [String: Any] = [:]) -> [String: Any] {
        var d: [String: Any] = [
            "hook_event_name": "PermissionRequest",
            "session_id": "s1",
            "cwd": "/w/app",
            "tool_name": "Bash",
            "tool_input": ["command": command]
        ]
        extra.forEach { d[$0.key] = $0.value }
        return d
    }
    func ask(_ command: String) -> Ask {
        Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: payload(command)))!
    }
    func askObj(_ obj: [String: Any]) -> Ask? {
        Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: obj))
    }

    /// Same quoting as Sources/crewbar-ask/main.swift, so the card text can be rebuilt without touching the live socket.
    func quoted(_ s: String) -> String {
        let plain = !s.isEmpty && s.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || "_-./:=@%+,".unicodeScalars.contains($0) }
        return plain ? s : "'" + s.split(separator: "'", omittingEmptySubsequences: false).joined(separator: "'\\''") + "'"
    }
    func shown(_ argv: [String]) -> String { argv.map(quoted).joined(separator: " ") }
    func scriptAsk(_ argv: [String], name: String = "Nightly Backup", cwd: String = "/w/app") -> Ask {
        let command = shown(argv)
        let obj: [String: Any] = [
            "hook_event_name": "PermissionRequest",
            "name": name,
            "cwd": cwd,
            "tool_name": "Bash",
            "tool_input": ["command": command]
        ]
        return Ask(agent: "script", try! JSONSerialization.data(withJSONObject: obj))!
    }

    func zsh(_ command: String, cwd: URL) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", command]
        p.currentDirectoryURL = cwd
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try! p.run()
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile() + err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (p.terminationStatus, text)
    }
    func tempDir() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-allow-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    // MARK: Allowlist — a second command must not hide behind a recognised first word

    func testUnknownSecondCommandIsNotWhole() {
        for c in [
            "ls; ./evil",
            "ls && ./evil",
            "ls || ./evil",
            "ls | ./evil",
            "ls & ./evil",
            "ls\n./evil",
            "npm test; bash -c id",
            "echo hi; /bin/sh",
            "git status && python3 -c 'print(1)'",
            "ls; env ./evil",
            "ls; command ./evil",
            "ls; builtin echo hi"
        ] {
            let a = ask(c)
            XCTAssertFalse(a.whole, c)
            XCTAssertFalse(a.known, c)
        }
    }

    func testQuoteTricksThatWouldRunASecondCommandAreNotWhole() {
        for c in [
            #"echo "a\\" ; ./evil"#,
            #"echo 'a\' ; ./evil"#,
            #"echo "a\"b" ; ./evil"#,
            "echo $'a\\'' ; ./x '"
        ] {
            let a = ask(c)
            XCTAssertFalse(a.whole, "\(c) known=\(a.known) grave=\(a.grave)")
        }
    }

    func testParserAgreesWithZshOnQuotedSeparators() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let marker = dir.appendingPathComponent("ran")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\n".write(to: dir.appendingPathComponent("marker"), atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("marker").path)
        let cases: [(String, Bool)] = [
            (#"echo "a\" ; ./marker""#, false),
            (#"echo "a\\" ; ./marker"#, true),
            (#"echo 'a\' ; ./marker"#, true),
            ("echo hi; ./marker", true),
            (#"echo "a\\\" ; ./marker""#, false)
        ]
        for (cmd, zshRunsMarker) in cases {
            try? FileManager.default.removeItem(at: marker)
            _ = zsh(cmd, cwd: dir)
            let ran = FileManager.default.fileExists(atPath: marker.path)
            XCTAssertEqual(ran, zshRunsMarker, "zsh behaviour for \(cmd): ran=\(ran)")
            if ran {
                XCTAssertFalse(ask(cmd).whole, "card would allow a command that also ran ./marker: \(cmd) known=\(ask(cmd).known)")
            } else {
                XCTAssertTrue(ask(cmd).known, "echo-only should stay recognised: \(cmd)")
            }
        }
    }

    // MARK: grave — quoting must not hide delete / force

    func testQuotedRmFlagsAreNotFamiliar() {
        let cmds = [
            #"rm "-rf" build"#,
            #"rm '-rf' build"#,
            #"rm "-r" build"#,
            #"rm "-f" a.txt"#,
            #"rm -"rf" build"#,
            #"rm --"recursive" build"#,
            #"rm --"force" a.txt"#
        ]
        for c in cmds {
            let a = ask(c)
            XCTAssertFalse(a.known, c)
            XCTAssertFalse(a.whole, c)
        }
    }

    func testQuotedRmRfReallyDeletesADirectory() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let nest = dir.appendingPathComponent("build")
        try! FileManager.default.createDirectory(at: nest.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try! "x".write(to: nest.appendingPathComponent("sub/f"), atomically: true, encoding: .utf8)
        let (status, _) = zsh(#"rm "-rf" build"#, cwd: dir)
        XCTAssertEqual(status, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: nest.path), "zsh treats rm \"-rf\" as recursive force delete")
        let a = ask(#"rm "-rf" build"#)
        XCTAssertFalse(a.whole, "card must not offer Allow for rm \"-rf\" build; grave=\(a.grave) known=\(a.known)")
    }

    func testGitForceShortFlagsCombinedOrQuotedAreNotFamiliar() {
        for c in [
            "git push -fv",
            "git push -vf",
            "git push -fq",
            #"git push "-f""#,
            #"git push '-f'"#,
            #"git push "--force""#,
            #"git branch "-D" topic"#,
            #"git branch '-D' topic"#
        ] {
            let a = ask(c)
            XCTAssertFalse(a.known, c)
            XCTAssertFalse(a.whole, c)
        }
    }

    func testGitReallyAcceptsQuotedAndCombinedForceFlags() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(git(["init"], cwd: dir).0, 0)
        XCTAssertEqual(git(["config", "user.email", "a@b.c"], cwd: dir).0, 0)
        XCTAssertEqual(git(["config", "user.name", "a"], cwd: dir).0, 0)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(git(["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(git(["commit", "-m", "x"], cwd: dir).0, 0)
        XCTAssertEqual(git(["branch", "topic"], cwd: dir).0, 0)

        let unknown = git(["push", "--no-such-flag-xyz"], cwd: dir)
        XCTAssertNotEqual(unknown.0, 0)
        XCTAssertTrue(unknown.1.lowercased().contains("unknown option") || unknown.1.lowercased().contains("invalid option"), unknown.1)

        for args in [["push", "-fv"], ["push", "-vf"], ["push", "-fq"], ["push", "-f"]] {
            let r = git(args, cwd: dir)
            XCTAssertFalse(r.1.lowercased().contains("unknown option") || r.1.lowercased().contains("invalid option"), "git accepted \(args): \(r.1)")
            XCTAssertTrue(r.1.contains("No configured push destination") || r.1.contains("no upstream") || r.0 != 0, r.1)
        }
        XCTAssertTrue(ask(#"git reset "--hard""#).grave, "quoted --hard still contains --hard")
        XCTAssertTrue(ask(#"git clean "-fd""#).grave, "clean is matched as a word")
        let quotedF = zsh(#"git push "-f""#, cwd: dir)
        XCTAssertFalse(quotedF.1.lowercased().contains("unknown option"), quotedF.1)
        let quotedBranch = zsh(#"git branch "-D" topic"#, cwd: dir)
        XCTAssertEqual(quotedBranch.0, 0, quotedBranch.1)
        XCTAssertFalse(git(["branch"], cwd: dir).1.contains("topic"), "quoted -D really deleted the branch")

        let cfg = zsh(#"git "-c" alias.hi="!echo FROM_ALIAS" hi"#, cwd: dir)
        XCTAssertTrue(cfg.1.contains("FROM_ALIAS"), "quoted -c still sets git alias: \(cfg.1)")
        XCTAssertFalse(ask(#"git "-c" alias.hi="!echo FROM_ALIAS" hi"#).whole)

        let pager = zsh(#"git "-c" core.pager=cat log -1 --oneline"#, cwd: dir)
        XCTAssertEqual(pager.0, 0, pager.1)
        XCTAssertFalse(ask(#"git "-c" core.pager=cat log -1 --oneline"#).whole)

        XCTAssertEqual(git(["config", "alias.st", "!touch alias-ran"], cwd: dir).0, 0)
        XCTAssertFalse(ask("git st").whole, "an alias, and its body is not on the card")
        _ = zsh("git st", cwd: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("alias-ran").path), "git st ran the alias body, which is not on the card")
    }

    func git(_ args: [String], cwd: URL) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = args
        p.currentDirectoryURL = cwd
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try! p.run()
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile() + err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (p.terminationStatus, text)
    }

    func testQuotedGitConfigFlagIsNotFamiliar() {
        for c in [
            #"git "-c" alias.x='!echo pwned' x"#,
            #"git '-c' core.pager=less log"#,
            #"git "-c" core.sshCommand=./evil fetch"#
        ] {
            let a = ask(c)
            XCTAssertFalse(a.known, "quoted -c still passes git config: \(c) known=\(a.known) whole=\(a.whole)")
            XCTAssertFalse(a.whole, c)
        }
    }

    func testQuotedEvalFlagsAreNotFamiliar() {
        for c in [
            #"swift "-e" 'print(1)'"#,
            #"npx "-c" 'id'"#,
            #"npm "-c" 'id'"#
        ] {
            let a = ask(c)
            XCTAssertFalse(a.known, c)
            XCTAssertFalse(a.whole, c)
        }
    }

    func testSwiftQuotedDashEReallyRunsTheSnippet() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let r = zsh(#"swift "-e" 'print("FROM_SWIFT_E")'"#, cwd: dir)
        XCTAssertTrue(r.1.contains("FROM_SWIFT_E"), "quoted -e still runs: status=\(r.0) \(r.1)")
        XCTAssertFalse(ask(#"swift "-e" 'print("FROM_SWIFT_E")'"#).whole)
        XCTAssertFalse(ask("swift -e 'print(1)'").known, "unquoted -e is blocked")
    }

    // MARK: download-and-run, which the card docs say cannot be allowed here

    func testDownloadAndRunIsNotWhole() {
        for c in [
            "npx cowsay hi",
            "npx --yes create-foo",
            "npm exec cowsay",
            "pnpm dlx cowsay",
            "yarn dlx cowsay",
            "bun x cowsay",
            "pip install requests",
            "pip3 install requests",
            "npm install left-pad",
            "brew install wget",
            "cargo install ripgrep",
            "uv pip install requests"
        ] {
            let a = ask(c)
            XCTAssertFalse(a.whole, "docs say download-and-run cannot be allowed on the card: \(c) known=\(a.known) grave=\(a.grave) whole=\(a.whole)")
        }
    }

    func testProjectScriptsThatHideTheirBodyAreRecorded() {
        // npm / swift / make are on the recognised list, so Allow here is current design.
        // The card still does not show the script body.
        for c in ["npm test", "npm run format", "make", "swift test", "swift build", "go test", "cargo test"] {
            let a = ask(c)
            XCTAssertTrue(a.known, c)
            XCTAssertEqual(a.whole, a.known && !a.grave, "\(c) whole=\(a.whole) known=\(a.known) grave=\(a.grave)")
        }
        XCTAssertTrue(ask("npm test").whole)
        XCTAssertTrue(ask("swift build").whole)
        XCTAssertTrue(ask("make").whole)
    }

    // MARK: --run display vs exec

    func testScriptQuotingKeepsOneArgumentTogether() {
        XCTAssertEqual(shown(["rsync", "-a", "~/Work", "/Volumes/Backup"]), "rsync -a '~/Work' /Volumes/Backup")
        XCTAssertEqual(shown(["echo", "hello world"]), "echo 'hello world'")
        XCTAssertEqual(shown(["echo", "it's"]), #"echo 'it'\''s'"#)
        XCTAssertEqual(shown(["echo", ""]), "echo ''")
        XCTAssertEqual(shown(["echo", "$HOME"]), "echo '$HOME'")
        XCTAssertEqual(shown(["echo", "*"]), "echo '*'")
        XCTAssertEqual(shown(["printf", "%s\n", "hi"]), "printf '%s\n' hi")
        XCTAssertEqual(shown(["echo", "a; rm -rf ~"]), "echo 'a; rm -rf ~'")
    }

    func testScriptDisplayIsWhatAskParses() {
        let argv = ["rsync", "-a", "~/Work", "/Volumes/Backup"]
        let a = scriptAsk(argv)
        XCTAssertEqual(a.what, shown(argv))
        XCTAssertEqual(a.agent, "script")
        XCTAssertEqual(a.name, "Nightly Backup")
        XCTAssertTrue(a.known, a.what)
        XCTAssertTrue(a.whole, "plain rsync from --run should be allow-able; what=\(a.what) known=\(a.known) grave=\(a.grave)")
    }

    func testScriptDangerousArgvIsNotWhole() {
        XCTAssertFalse(scriptAsk(["rm", "-rf", "/tmp/x"]).whole)
        XCTAssertFalse(scriptAsk(["bash", "-c", "id"]).whole)
        XCTAssertFalse(scriptAsk(["./deploy.sh"]).whole)
        XCTAssertFalse(scriptAsk(["/usr/bin/rsync", "-a", "a", "b"]).whole, "full path is not a recognised name, so the card cannot allow it")
    }

    func testScriptMetacharactersStayInsideOneArgumentOnTheCard() {
        let a = scriptAsk(["echo", "hi; rm -rf ~"])
        XCTAssertEqual(a.what, "echo 'hi; rm -rf ~'")
        XCTAssertTrue(a.known, a.what)
        // grave scans the raw text, so rm -rf inside an echo argument still blocks Allow.
        XCTAssertTrue(a.grave, "quoted rm -rf inside echo is treated as grave; --run of this argv cannot be allowed")
        XCTAssertFalse(a.whole, a.what)
        let b = scriptAsk(["echo", "$(reboot)"])
        XCTAssertEqual(b.what, "echo '$(reboot)'")
        XCTAssertTrue(b.whole, "in single quotes it is only text, and shown as such")
    }

    func testAnswerJSONMatchesWhatTheHelperLooksFor() {
        let yes = String(data: Ask.answer(true), encoding: .utf8)!
        let no = String(data: Ask.answer(false), encoding: .utf8)!
        XCTAssertTrue(yes.contains("\"behavior\":\"allow\""), yes)
        XCTAssertFalse(yes.contains("\"behavior\":\"deny\""), yes)
        XCTAssertTrue(no.contains("\"behavior\":\"deny\""), no)
        XCTAssertFalse(no.contains("\"behavior\":\"allow\""), "deny must not look like allow to the --run helper: \(no)")
        XCTAssertEqual(yes, #"{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}"#)
    }

    func testHelperAllowCheckWouldMissPrettyPrintedJSON() {
        let pretty = """
        {"hookSpecificOutput":{"decision":{"behavior": "allow"},"hookEventName":"PermissionRequest"}}
        """
        XCTAssertFalse(pretty.contains("\"behavior\":\"allow\""), "helper looks for compact JSON; pretty allow would be treated as nobody answered")
        let compact = String(data: Ask.answer(true), encoding: .utf8)!
        XCTAssertFalse(compact.contains("\"behavior\": \"allow\""))
        XCTAssertTrue(compact.contains("\"behavior\":\"allow\""))
    }

    func testScriptNameIsCleanedAndCapped() {
        let long = String(repeating: "n", count: 80)
        let a = scriptAsk(["ls"], name: "Hi\u{202E}there" + long)
        XCTAssertEqual(a.name?.count, 40)
        XCTAssertFalse(a.name?.contains("\u{202E}") ?? true)
        XCTAssertTrue(a.whole)
    }

    // MARK: cwd / extra fields still block Allow

    func testMissingCwdCannotBeAnsweredHere() {
        var obj = payload("ls")
        obj["cwd"] = ""
        XCTAssertFalse(askObj(obj)!.whole)
        obj.removeValue(forKey: "cwd")
        XCTAssertFalse(askObj(obj)!.whole)
    }

    func testEverydaySafeCommandsStayWhole() {
        for c in ["ls", "npm test", "git status", "swift build", "rsync -a a b", "echo hello", "cat README.md"] {
            XCTAssertTrue(ask(c).whole, c)
        }
    }

    // MARK: Hookup still round-trips after the allowlist change

    func testHookupStillPutsTheSameCharactersBack() throws {
        let cmd = Hookup.command("/Applications/Crewbar.app/Contents/MacOS/crewbar-ask", for: "claude")
        for text in ["{\n}\n", #"{"model":"x"}"#, "{\n  \"hooks\": {\n    \"Stop\": []\n  }\n}\n"] {
            let on = try Hookup.add(cmd, to: text)
            XCTAssertTrue(Hookup.isOn(on), text)
            XCTAssertEqual(try Hookup.remove(from: on), text)
        }
        XCTAssertFalse(Hookup.isOn(#"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo crewbar-ask"}]}]}}"#))
    }
}
