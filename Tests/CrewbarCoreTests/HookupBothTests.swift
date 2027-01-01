import XCTest
@testable import CrewbarCore

/// An agent's tick stands for both of its lines, approving here and taking turns: written in one go, and taken out in one go.
final class HookupBothTests: XCTestCase {
    private let helper = "/Applications/Crewbar.app/Contents/MacOS/crewbar-ask"
    private let theirs = "{\n  \"model\": \"opus\",\n  \"hooks\": {\n    \"PreToolUse\": [\n      {\n        \"matcher\": \"Bash\",\n        \"hooks\": [ { \"type\": \"command\", \"command\": \"echo mine\" } ]\n      }\n    ]\n  }\n}\n"
    private func all(_ yes: Bool, _ text: String, _ agent: String) throws -> String {
        try Hookup.Event.allCases.reduce(text) { try yes ? Hookup.add(Hookup.command(helper, for: agent, $1), to: $0, $1) : Hookup.remove(from: $0, $1) }
    }
    private func isJSON(_ s: String) -> Bool { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) != nil }

    func testBothComeAndGoTogether() throws {
        for agent in ["claude", "codex"] {
            for start in ["", "{}\n", theirs] {
                let on = try all(true, start, agent)
                for e in Hookup.Event.allCases { XCTAssertTrue(Hookup.isOn(on, e), "\(agent) \(e)") }
                XCTAssertTrue(isJSON(on), on)
                let off = try all(false, on, agent)
                for e in Hookup.Event.allCases { XCTAssertFalse(Hookup.isOn(off, e), "\(agent) \(e)") }
                XCTAssertFalse(off.contains("crewbar-ask"), off)
                if start == theirs { XCTAssertTrue(on.contains("echo mine")); XCTAssertTrue(off.contains("echo mine")); XCTAssertTrue(isJSON(off), off) }
                XCTAssertEqual(try all(true, on, agent), on, "said twice, written once")
            }
        }
    }
    /// From before the two went together, one may stand alone. Taking both out leaves nothing of ours, and whoever else has a line there keeps it.
    func testOneLeftOverFromBefore() throws {
        for agent in ["claude", "codex"] {
            for e in Hookup.Event.allCases {
                let half = try Hookup.add(Hookup.command(helper, for: agent, e), to: theirs, e)
                XCTAssertTrue(Hookup.isOn(half, e)); XCTAssertEqual(Hookup.Event.allCases.filter { Hookup.isOn(half, $0) }, [e])
                let gone = try all(false, half, agent)
                XCTAssertFalse(gone.contains("crewbar-ask"), gone); XCTAssertTrue(gone.contains("echo mine")); XCTAssertTrue(isJSON(gone))
                let whole = try all(true, half, agent)
                for x in Hookup.Event.allCases { XCTAssertTrue(Hookup.isOn(whole, x)) }
            }
        }
    }
    /// A file we cannot read is left alone, by both.
    func testAFileWeCannotRead() {
        XCTAssertThrowsError(try all(true, "{ not json", "claude")); XCTAssertThrowsError(try all(false, "{ not json", "claude"))
    }
}
