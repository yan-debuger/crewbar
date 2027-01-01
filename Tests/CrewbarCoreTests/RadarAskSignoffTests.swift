import XCTest
@testable import CrewbarCore

/// This round: a stolen id must not hide the real app, sandbox leave must stay honest, ids must stay unique.
final class RadarAskSignoffTests: XCTestCase {
    func app(_ id: String, name: String, file: String, bundle: String, open: Bool, path: String? = nil) -> Known.App {
        .init(id: id, bundle: bundle, name: name, path: path ?? "/A/\(file).app", open: open)
    }

    var gemini: Known.App { app("gemini", name: "Gemini", file: "Gemini", bundle: "com.google.GeminiMacOS", open: true) }
    var kiro: Known.App { app("kiro", name: "Kiro", file: "Kiro", bundle: "dev.kiro.desktop", open: false) }
    var jan: Known.App { app("jan", name: "Jan", file: "Jan", bundle: "jan.ai.app", open: true) }
    var qwen: Known.App { app("qwen", name: "千问办公", file: "QwenWorkCN", bundle: "cn.qwenwork.desktop.mac", open: false) }

    func found(_ filled: [Agent], bundle: String) -> Agent? { filled.first { $0.found && $0.app == bundle } }

    func ask(_ input: [String: Any], command: String? = nil) -> Ask? {
        var body = input
        if let command { body["command"] = command }
        return Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "cwd": "/private/tmp",
            "tool_name": "Bash", "tool_input": body
        ]))
    }

    // MARK: Known.fill — stolen id, unique ids, closed apps still listed

    /// Path already tied this feed to Kiro. The real Gemini line must come back, even if its usual id is taken.
    func testStolenGeminiIdStillLeavesTheRealGeminiApp() {
        let filled = Known.fill([Agent(id: "gemini", name: "My Notes", app: "Kiro")], with: [gemini, kiro]) { _ in "/A/Kiro.app" }
        XCTAssertEqual(filled.first { $0.id == "gemini" && !$0.found }?.open, false)
        let real = found(filled, bundle: gemini.bundle)
        XCTAssertNotNil(real, "real Gemini missing: \(filled.map { "\($0.id) found=\($0.found) app=\($0.app ?? "-")" })")
        XCTAssertEqual(real?.open, true)
        XCTAssertEqual(real?.name, "Gemini")
        XCTAssertNotEqual(real?.id, "gemini", "real Gemini reused the stolen id")
        XCTAssertEqual(Set(filled.map(\.id)).count, filled.count, "duplicate ids: \(filled.map(\.id))")
    }

    /// Filename tied this feed to Jan. Real Kiro must stay, with its own id.
    func testStolenKiroIdStillLeavesTheRealKiroApp() {
        let filled = Known.fill([Agent(id: "kiro", name: "Kiro", app: "Jan")], with: [jan, kiro]) { _ in nil }
        XCTAssertEqual(filled.first { $0.id == "kiro" && !$0.found }?.open, true)
        let real = found(filled, bundle: kiro.bundle)
        XCTAssertNotNil(real, "real Kiro missing: \(filled.map { "\($0.id) found=\($0.found)" })")
        XCTAssertEqual(real?.open, false)
        XCTAssertEqual(Set(filled.map(\.id)).count, filled.count, "duplicate ids: \(filled.map(\.id))")
    }

    /// feeds.md allows dots in an id. A second feed named after Gemini's bundle must not share an id with the rescued Gemini line.
    func testAFeedWhoseIdIsTheBundleDoesNotCollideWithTheRescuedApp() {
        let filled = Known.fill(
            [Agent(id: "gemini", name: "Notes", app: "Kiro"), Agent(id: "com.google.GeminiMacOS", name: "Bundle Feed")],
            with: [gemini, kiro]
        ) { $0.id == "gemini" ? "/A/Kiro.app" : nil }
        let ids = filled.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "bundle id collided: \(ids)")
        XCTAssertNotNil(found(filled, bundle: gemini.bundle), "real Gemini missing: \(ids)")
        XCTAssertTrue(filled.contains { $0.id == "com.google.GeminiMacOS" && !$0.found })
    }

    /// Two stolen ids at once: both real apps stay, and every id is still unique.
    func testTwoStolenIdsLeaveBothRealAppsWithUniqueIds() {
        let filled = Known.fill(
            [Agent(id: "gemini", name: "A", app: "Jan"), Agent(id: "kiro", name: "B", app: "QwenWorkCN")],
            with: [gemini, kiro, jan, qwen]
        ) { _ in nil }
        XCTAssertNotNil(found(filled, bundle: gemini.bundle), filled.map(\.id).joined(separator: ","))
        XCTAssertNotNil(found(filled, bundle: kiro.bundle), filled.map(\.id).joined(separator: ","))
        XCTAssertNil(found(filled, bundle: jan.bundle), "Jan should have merged into the gemini feed")
        XCTAssertNil(found(filled, bundle: qwen.bundle), "Qwen should have merged into the kiro feed")
        XCTAssertEqual(Set(filled.map(\.id)).count, filled.count, "duplicate ids: \(filled.map(\.id))")
        XCTAssertNotEqual(found(filled, bundle: gemini.bundle)?.id, "gemini")
        XCTAssertNotEqual(found(filled, bundle: kiro.bundle)?.id, "kiro")
    }

    /// Closed found apps must still be in the filled list, or the silent row cannot show them.
    func testClosedKnownAppsStayInTheFilledList() {
        let filled = Known.fill([Agent(id: "notes", name: "Notes")], with: [kiro, qwen, gemini]) { _ in nil }
        XCTAssertEqual(found(filled, bundle: kiro.bundle)?.open, false)
        XCTAssertEqual(found(filled, bundle: qwen.bundle)?.open, false)
        XCTAssertEqual(found(filled, bundle: gemini.bundle)?.open, true)
        XCTAssertEqual(filled.filter(\.found).count, 3)
    }

    /// Same known id and no other match: still one line. The documented id merge.
    func testSameIdWithoutAPathStillMergesOnce() {
        let filled = Known.fill([Agent(id: "gemini", name: "My Gemini")], with: [gemini, kiro]) { _ in nil }
        XCTAssertEqual(filled.filter { $0.app == gemini.bundle || $0.id == "gemini" }.count, 1)
        XCTAssertEqual(filled.first { $0.id == "gemini" }?.open, true)
        XCTAssertEqual(filled.first { $0.id == "gemini" }?.found, false)
        XCTAssertNotNil(found(filled, bundle: kiro.bundle))
    }

    /// Credits never enter the match loop. A credits id of gemini must not swallow Gemini, and ids stay unique.
    func testCreditsStealingGeminiIdDoesNotHideGemini() {
        var credits = Agent(id: "gemini", name: "Credits")
        credits.credits = [Credit("gift", "1")]
        let filled = Known.fill([credits], with: [gemini, kiro]) { _ in nil }
        XCTAssertNotNil(found(filled, bundle: gemini.bundle), filled.map { "\($0.id) loose=\($0.loose) found=\($0.found)" }.joined(separator: "; "))
        XCTAssertEqual(filled.last?.loose, true)
        XCTAssertEqual(Set(filled.map(\.id)).count, filled.count, "duplicate ids: \(filled.map(\.id))")
    }

    // MARK: sandbox_permissions — recognise the two known words, refuse to guess the rest

    func testRequireEscalatedMarksUnboxedAndCanStillBeWhole() {
        let a = ask(["command": "echo hello", "description": "outside?", "sandbox_permissions": "require_escalated"])
        XCTAssertEqual(a?.unboxed, true)
        XCTAssertEqual(a?.whole, true)
        XCTAssertEqual(a?.what, "echo hello")
    }

    func testUseDefaultIsNotUnboxed() {
        let a = ask(["command": "echo hello", "sandbox_permissions": "use_default"])
        XCTAssertEqual(a?.unboxed, false)
        XCTAssertEqual(a?.whole, true)
    }

    func testUnknownSandboxWordsAreNotAllowable() {
        for word: Any in ["with_additional_permissions", "require_escalated ", "REQUIRE_ESCALATED", "Require_Escalated", "", "escalated", true, 1, ["require_escalated"], ["network": true]] {
            let a = ask(["command": "echo hello", "sandbox_permissions": word])
            XCTAssertEqual(a?.whole, false, "guessed at \(word)")
            XCTAssertEqual(a?.unboxed, false, "marked unboxed for \(word)")
        }
    }

    func testRequireEscalatedDoesNotSkipTheUsualBlocks() {
        XCTAssertEqual(ask(["command": "python3 -c 'print(1)'", "sandbox_permissions": "require_escalated"])?.whole, false)
        XCTAssertEqual(ask(["command": "rm -rf x", "sandbox_permissions": "require_escalated"])?.whole, false)
        XCTAssertEqual(ask(["command": "echo hello", "sandbox_permissions": "require_escalated", "cwd": "/tmp"])?.whole, false, "unknown extra field")
        XCTAssertEqual(ask(["command": "curl https://example.com", "sandbox_permissions": "require_escalated"])?.whole, false)
        XCTAssertEqual(ask(["command": "bash -c id", "sandbox_permissions": "require_escalated"])?.whole, false)
    }

    /// The card can still offer Allow for a familiar read of a path outside the folder, now also outside the sandbox.
    func testRequireEscalatedStillAllowsAFamiliarReadOutsideTheFolder() {
        let a = ask(["command": "cat /etc/hosts", "sandbox_permissions": "require_escalated"])
        XCTAssertEqual(a?.known, true)
        XCTAssertEqual(a?.unboxed, true)
        XCTAssertEqual(a?.whole, true, "cat /etc/hosts with sandbox leave is allow-able on the card")
    }

    func testRequireEscalatedStillAllowsGitPush() {
        let a = ask(["command": "git push", "sandbox_permissions": "require_escalated"])
        XCTAssertEqual(a?.whole, true)
        XCTAssertEqual(a?.unboxed, true)
    }

    func testSandboxPermissionsOnWebFetchCannotBeAllowed() {
        let a = Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "cwd": "/private/tmp", "tool_name": "WebFetch",
            "tool_input": ["url": "https://example.com", "prompt": "sum", "sandbox_permissions": "require_escalated"]
        ]))
        XCTAssertEqual(a?.whole, false)
    }

    func testMissingSandboxPermissionsStaysBoxed() {
        let a = ask(["command": "echo hello"])
        XCTAssertEqual(a?.unboxed, false)
        XCTAssertEqual(a?.whole, true)
    }

    /// Extra top-level Codex keys must not block Allow; only tool_input keys count.
    func testCodexTopLevelTurnIdDoesNotBlockAllow() {
        let a = Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "turn_id": "2", "cwd": "/private/tmp",
            "model": "m", "permission_mode": "default", "tool_name": "Bash",
            "tool_input": ["command": "echo hello", "description": "x", "sandbox_permissions": "require_escalated"]
        ]))
        XCTAssertEqual(a?.whole, true)
        XCTAssertEqual(a?.unboxed, true)
    }
}
