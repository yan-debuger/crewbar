import XCTest
@testable import CrewbarCore

final class TrustTests: XCTestCase {
    let file = "/Users/a/.codex/hooks.json"
    func hooks(_ events: [Hookup.Event], _ start: String = "") throws -> String { try events.reduce(start) { try Hookup.add(Hookup.command("/A/Crewbar.app/Contents/MacOS/crewbar-ask", for: "codex", $1), to: $0, $1) } }
    func state(_ name: String, _ i: Int = 0) -> String { "[hooks.state.\"\(file):\(name):\(i):0\"]\ntrusted_hash = \"sha256:1\"\n\n" }
    func ok(_ h: String, _ c: String) -> Bool { Hookup.trusted(h, file: file, config: c) }
    func testNothingOfOursNeedsNothing() { XCTAssertTrue(ok("", "")); XCTAssertTrue(ok(#"{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"echo"}]}]}}"#, "")) }
    func testEachLineNeedsItsOwnTrust() throws {
        let h = try hooks([.permission, .start])
        XCTAssertFalse(ok(h, "")); XCTAssertFalse(ok(h, state("permission_request"))); XCTAssertTrue(ok(h, state("permission_request") + state("pre_tool_use")))
        XCTAssertTrue(ok(try hooks([.permission]), state("permission_request")))
    }
    func testAnotherFilesTrustIsNotOurs() throws { XCTAssertFalse(ok(try hooks([.permission]), state("permission_request").replacingOccurrences(of: "/Users/a", with: "/work"))) }
    func testAHeadingWithoutAHashIsNotTrust() throws { XCTAssertFalse(ok(try hooks([.permission]), "[hooks.state.\"\(file):permission_request:0:0\"]\nenabled = true\n[tui]\ntrusted_hash = \"x\"")) }
    func testThePlaceCounts() throws {
        let h = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo"}]},{"hooks":[{"type":"command","command":\#(Hookup.quoted(Hookup.command("/A/crewbar-ask", for: "codex")))}]}]}}"#
        XCTAssertFalse(ok(h, state("permission_request"))); XCTAssertTrue(ok(h, state("permission_request", 1)))
    }
}
