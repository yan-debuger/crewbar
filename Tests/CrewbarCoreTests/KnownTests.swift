import XCTest
@testable import CrewbarCore

final class KnownTests: XCTestCase {
    func app(_ id: String, _ open: Bool) -> Known.App { .init(id: id, bundle: "b.\(id)", name: id.uppercased(), path: "/A/\(id).app", open: open) }
    func testAddsWhatHasNoFeedAndSaysWhoIsOpen() {
        let a = Known.fill([Agent(id: "codex", name: "Codex", app: "x")], with: [app("codex", true), app("kiro", false)]) { _ in "/A/codex.app" }
        XCTAssertEqual(a.map(\.id), ["codex", "kiro"]); XCTAssertEqual(a.map(\.open), [true, false]); XCTAssertEqual(a.map(\.found), [false, true])
    }
    func testAFeedUnderAnotherIdIsTheSameApp() { XCTAssertEqual(Known.fill([Agent(id: "mine", name: "M", app: "x")], with: [app("kiro", true)]) { _ in "/A/kiro.app" }.map(\.id), ["mine"]) }
    func testTheSameIdIsNeverThereTwice() { XCTAssertEqual(Known.fill([Agent(id: "kiro", name: "K")], with: [app("kiro", true)]) { _ in nil }.count, 1) }
    func testCreditsStayLast() {
        var c = Agent(id: "loose", name: "Credits"); c.credits = [Credit("a", "1")]
        XCTAssertEqual(Known.fill([c], with: [app("kiro", true)]) { _ in nil }.map(\.id), ["kiro", "loose"])
    }
    func testSaysOpenInsteadOfNoStatus() {
        func line(_ open: Bool?) -> String { var a = Agent(id: "x", name: "X"); a.blind = true; a.open = open; return Snapshot([a]).crew[0].line }
        XCTAssertEqual(line(true), say("App open", "已打开")); XCTAssertEqual(line(false), say("Not open", "未打开")); XCTAssertEqual(line(nil), say("No status", "状态不可用"))
    }
    func testListHasNoDoubles() { XCTAssertEqual(Set(Known.apps.map(\.id)).count, Known.apps.count); XCTAssertEqual(Set(Known.apps.map(\.bundle)).count, Known.apps.count) }
}
