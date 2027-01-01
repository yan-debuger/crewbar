import XCTest
@testable import CrewbarCore

/// This round: Codex trust is only read, Join depends on that answer, sandbox leave stays labelled.
final class JoinSignoffTests: XCTestCase {
    let file = "/Users/a/.codex/hooks.json"
    let helper = "/A/Crewbar.app/Contents/MacOS/crewbar-ask"

    func hooks(_ events: [Hookup.Event], after start: String = "") throws -> String {
        try events.reduce(start) { try Hookup.add(Hookup.command(helper, for: "codex", $1), to: $0, $1) }
    }
    func heading(_ name: String, _ i: Int = 0, _ j: Int = 0, path: String? = nil) -> String {
        "[hooks.state.\"\(path ?? file):\(name):\(i):\(j)\"]"
    }
    func trustedBlock(_ name: String, _ i: Int = 0, _ j: Int = 0, path: String? = nil) -> String {
        heading(name, i, j, path: path) + "\ntrusted_hash = \"sha256:1\"\n\n"
    }
    func ok(_ h: String, _ c: String, path: String? = nil) -> Bool {
        Hookup.trusted(h, file: path ?? file, config: c)
    }

    // MARK: Hookup.trusted — the cases TrustTests already covers, plus the edges

    func testTrustTestsStillHoldOnAFreshHooksFile() throws {
        let both = try hooks([.permission, .start])
        XCTAssertFalse(ok(both, ""))
        XCTAssertFalse(ok(both, trustedBlock("permission_request")))
        XCTAssertTrue(ok(both, trustedBlock("permission_request") + trustedBlock("pre_tool_use")))
        XCTAssertTrue(ok(try hooks([.permission]), trustedBlock("permission_request")))
        XCTAssertTrue(ok("", ""))
        XCTAssertTrue(ok(#"{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"echo"}]}]}}"#, ""))
    }

    /// add() puts our group last, so a foreign hook keeps its place and its trust.
    func testAddPutsOursLastAndTrustFollows() throws {
        let start = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo"}]}]}}"#
        let h = try hooks([.permission], after: start)
        XCTAssertTrue(Hookup.isOn(h))
        XCTAssertTrue(h.contains("echo"), h)
        XCTAssertTrue(ok(h, trustedBlock("permission_request", 1)), "missed our hook at index 1 after add: \(h)")
        XCTAssertFalse(ok(h, trustedBlock("permission_request", 0)), "looked at the foreign hook's slot")
    }

    /// Slot 0 was trusted for somebody else's hook. After we insert at the front, that old hash still sits on :0:0.
    func testAnOldTrustOnSlotZeroIsNotOursAfterWeInsertInFront() throws {
        let start = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo"}]}]}}"#
        let before = trustedBlock("permission_request", 0)
        XCTAssertTrue(ok(start, before), "the foreign hook at 0 was the one that table belonged to")
        let h = try hooks([.permission], after: start)
        XCTAssertTrue(Hookup.isOn(h))
        XCTAssertFalse(ok(h, before), "stale trust for the old slot 0 counted as trusting Crewbar:\n\(h)")
    }

    /// Two hooks in one group: Codex's second number is the hook inside the group.
    func testASecondHookInTheSameGroupNeedsJ() throws {
        let cmd = Hookup.quoted(Hookup.command(helper, for: "codex"))
        let h = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo"},{"type":"command","command":\#(cmd)}]}]}}"#
        XCTAssertFalse(ok(h, trustedBlock("permission_request", 0, 0)))
        XCTAssertTrue(ok(h, trustedBlock("permission_request", 0, 1)), "missed j=1")
    }

    func testTheOtherEventsTrustDoesNotCoverThisOne() throws {
        let h = try hooks([.permission, .start])
        XCTAssertFalse(ok(h, trustedBlock("pre_tool_use")))
        XCTAssertFalse(ok(h, trustedBlock("permission_request") + trustedBlock("pre_tool_use", 1)), "start landed at 0 after add, not 1")
    }

    /// A resolved path and the path Codex wrote have to be the same string, or trust is never seen.
    func testADifferentHooksPathIsNotOurs() throws {
        let h = try hooks([.permission])
        XCTAssertTrue(ok(h, trustedBlock("permission_request", path: file)))
        XCTAssertTrue(ok(h, trustedBlock("permission_request", path: "/private/tmp/hooks.json"), path: "/private/tmp/hooks.json"))
        XCTAssertFalse(ok(h, trustedBlock("permission_request", path: "/private/tmp/hooks.json"), path: "/tmp/hooks.json"),
                       "symlink path /tmp vs /private/tmp must not count as the same file")
    }

    /// prefix(while: != "[") stops at the first bracket, even inside a string on the same table.
    func testABracketBeforeTheHashHidesARealTrust() throws {
        let h = try hooks([.permission])
        let config = heading("permission_request") + "\nnote = \"see [docs]\"\ntrusted_hash = \"sha256:1\"\n"
        XCTAssertTrue(ok(h, config), "real trusted_hash after a bracketed string was missed:\n\(config)")
    }

    /// contains("trusted_hash") also matches a longer key, and a comment.
    func testACommentOrALongerKeyIsNotTrust() throws {
        let h = try hooks([.permission])
        let comment = heading("permission_request") + "\n# trusted_hash = \"sha256:1\"\nenabled = true\n"
        XCTAssertFalse(ok(h, comment), "a comment counted as trust")
        let longer = heading("permission_request") + "\nuntrusted_hash = \"sha256:1\"\n"
        XCTAssertFalse(ok(h, longer), "untrusted_hash counted as trusted_hash")
        let pending = heading("permission_request") + "\ntrusted_hash_pending = true\n"
        XCTAssertFalse(ok(h, pending), "trusted_hash_pending counted as trust")
    }

    /// The first heading wins. A comment that quotes the heading can hide the real table.
    func testACommentedHeadingDoesNotStealTheRealTable() throws {
        let h = try hooks([.permission])
        let config = "# see \(heading("permission_request")) later\n" + trustedBlock("permission_request")
        XCTAssertTrue(ok(h, config), "commented heading hid the real trust table")
    }

    /// Broken JSON holds nothing of ours. "Trust it in Codex" would be the wrong advice, so no reminder.
    func testUnreadableHooksNeedNoReminder() {
        XCTAssertTrue(ok("{", ""))
        XCTAssertTrue(ok(#"{"hooks":[]}"#, ""))
        XCTAssertTrue(ok(#"{"hooks":{"PermissionRequest":{}}}"#, ""))
    }

    func testClaudeNamedHookInCodexFileStillNeedsTrust() throws {
        let h = try Hookup.add(Hookup.command(helper, for: "claude"), to: "")
        XCTAssertTrue(Hookup.isOn(h))
        XCTAssertFalse(ok(h, ""), "our line under another agent name skipped the trust check")
        XCTAssertTrue(ok(h, trustedBlock("permission_request")))
    }

    func testStartHookUsesPreToolUseAndIndexZeroWhenAddedFirst() throws {
        let h = try hooks([.start])
        XCTAssertTrue(Hookup.isOn(h, .start))
        XCTAssertFalse(Hookup.isOn(h))
        XCTAssertFalse(ok(h, ""))
        XCTAssertTrue(ok(h, trustedBlock("pre_tool_use")))
        XCTAssertFalse(ok(h, trustedBlock("permission_request")), "permission trust covered a start hook")
    }

    func testForeignHookThatMentionsTheHelperIsIgnored() {
        let h = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo crewbar-ask"}]}]}}"#
        XCTAssertTrue(ok(h, ""), "a foreign echo was treated as ours and demanded trust")
    }

    // MARK: Known.fill — last round's unique ids, still

    func testRescuedBundleIdStaysUniqueWhenAFeedAlreadyTookIt() {
        let gemini = Known.App(id: "gemini", bundle: "com.google.GeminiMacOS", name: "Gemini", path: "/A/Gemini.app", open: true)
        let kiro = Known.App(id: "kiro", bundle: "dev.kiro.desktop", name: "Kiro", path: "/A/Kiro.app", open: false)
        let filled = Known.fill(
            [Agent(id: "gemini", name: "Notes", app: "Kiro"), Agent(id: "com.google.GeminiMacOS", name: "Bundle Feed")],
            with: [gemini, kiro]
        ) { $0.id == "gemini" ? "/A/Kiro.app" : nil }
        let ids = filled.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "bundle id collided: \(ids)")
        XCTAssertNotNil(filled.first { $0.found && $0.app == gemini.bundle })
    }

    // MARK: sandbox leave — labelled, still blocked when the command is not readable

    func ask(_ command: String, box: String = "require_escalated") -> Ask? {
        Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "cwd": "/private/tmp",
            "tool_name": "Bash", "tool_input": ["command": command, "sandbox_permissions": box]
        ]))
    }

    func testSandboxLeaveStillShowsTheWholeFamiliarCommand() {
        let a = ask("git push")
        XCTAssertEqual(a?.unboxed, true)
        XCTAssertEqual(a?.whole, true)
        XCTAssertEqual(a?.what, "git push")
    }

    func testSecretsAreNotReadFromTheCard() {
        let ssh = ask("cat /Users/a/.ssh/id_rsa")
        XCTAssertEqual(ssh?.known, true)
        XCTAssertEqual(ssh?.unboxed, true)
        XCTAssertEqual(ssh?.whole, false); XCTAssertEqual(ssh?.secret, true)
        let env = ask("cat /Users/a/.codex/config.toml")
        XCTAssertEqual(env?.whole, false)
        for c in ["cat .env", "head -3 ~/.aws/credentials", "grep key server.pem"] { XCTAssertEqual(ask(c)?.secret, true, c) }
        for c in ["cat .env.example", "cat environment.md", "ls docs", "git push", "cat Sources/Credentials/View.swift.md"] { XCTAssertNotEqual(ask(c)?.secret, true, c) }
    }

    func testSandboxLeaveStillRefusesUnknownAndGrave() {
        XCTAssertEqual(ask("python3 -c 'print(1)'")?.whole, false)
        XCTAssertEqual(ask("rm -rf x")?.whole, false)
        XCTAssertEqual(ask("curl https://example.com")?.whole, false)
        XCTAssertEqual(ask("git push --force")?.whole, false)
    }
}
