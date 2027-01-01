import XCTest
@testable import CrewbarCore

/// What Codex 0.180 really sends when a command has to leave its sandbox.
final class CodexAskTests: XCTestCase {
    func ask(_ box: Any?, _ command: String = "echo hello") -> Ask? {
        var input: [String: Any] = ["command": command, "description": "Run it outside the sandbox?"]; input["sandbox_permissions"] = box
        return Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: ["session_id": "1", "turn_id": "2", "cwd": "/private/tmp", "hook_event_name": "PermissionRequest", "model": "m", "permission_mode": "default", "tool_name": "Bash", "tool_input": input]))
    }
    func testLeavingTheSandboxCanBeAllowedAndIsSaid() { XCTAssertEqual(ask("require_escalated")?.whole, true); XCTAssertEqual(ask("require_escalated")?.unboxed, true) }
    func testStayingInsideSaysNothing() { XCTAssertEqual(ask("use_default")?.whole, true); XCTAssertEqual(ask("use_default")?.unboxed, false); XCTAssertEqual(ask(nil)?.unboxed, false) }
    func testAnythingElseIsNotGuessedAt() { XCTAssertEqual(ask("with_additional_permissions")?.whole, false); XCTAssertEqual(ask(true)?.whole, false) }
    func testStillNoYesForWhatCannotBeRead() { XCTAssertEqual(ask("require_escalated", "python3 -c 'print(1)'")?.whole, false); XCTAssertEqual(ask("require_escalated", "rm -rf x")?.whole, false) }
}
