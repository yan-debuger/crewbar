import XCTest
@testable import CrewbarCore

final class HoldHookTests: XCTestCase {
    let ask = Hookup.command("/A/crewbar-ask", for: "claude"), hold = Hookup.command("/A/crewbar-ask", for: "claude", .start)
    func testTheTwoSwitchesLeaveEachOtherAlone() throws {
        for text in ["", "{}", "{\n  \"model\": \"x\"\n}\n", "{\"hooks\": {\"PreToolUse\": [{\"matcher\": \"Bash\", \"hooks\": [{\"type\": \"command\", \"command\": \"mine\"}]}]}}"] {
            let one = try Hookup.add(ask, to: text), both = try Hookup.add(hold, to: one, .start)
            XCTAssertTrue(Hookup.isOn(both)); XCTAssertTrue(Hookup.isOn(both, .start)); XCTAssertFalse(Hookup.isOn(one, .start))
            XCTAssertEqual(try Hookup.remove(from: both, .start), one)
            let left = try Hookup.remove(from: both); XCTAssertFalse(Hookup.isOn(left)); XCTAssertTrue(Hookup.isOn(left, .start))
        }
    }
    func testTheEntryIsForShellCommands() throws {
        let d = try JSONSerialization.jsonObject(with: Data(Hookup.add(hold, to: "", .start).utf8)) as? [String: Any]
        let e = ((d?["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]])?.first
        XCTAssertEqual(e?["matcher"] as? String, "Bash"); XCTAssertEqual(((e?["hooks"] as? [[String: Any]])?.first)?["timeout"] as? Int, 600); XCTAssertTrue(hold.contains(" --hold claude "))
    }
}
