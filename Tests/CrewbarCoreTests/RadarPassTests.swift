import XCTest
@testable import CrewbarCore

/// Tries to make Known.fill miss an app, show it twice, or drop the open flag.
final class RadarPassTests: XCTestCase {
    func app(_ id: String, _ open: Bool, path: String? = nil) -> Known.App {
        .init(id: id, bundle: "b.\(id)", name: id.uppercased(), path: path ?? "/A/\(id).app", open: open)
    }

    func testTheListStillHasEighteenUniqueApps() {
        XCTAssertEqual(Known.apps.count, 18)
        XCTAssertEqual(Set(Known.apps.map(\.id)).count, 18)
        XCTAssertEqual(Set(Known.apps.map(\.bundle)).count, 18)
        XCTAssertFalse(Known.apps.contains { $0.id == "claude" }, "Claude is added by Radar, not this list")
    }

    /// Feeds on this Mac name the app the way Finder does. Matching is by path, so the feed id can stay.
    func testAFeedNamedLikeTheAppStillGetsTheOpenFlag() {
        let a = Known.fill([Agent(id: "cursor", name: "Cursor", app: "Grok Build")], with: [app("cursor", true, path: "/Applications/Grok Build.app")]) { _ in "/Applications/Grok Build.app" }
        XCTAssertEqual(a.map(\.id), ["cursor"])
        XCTAssertEqual(a.first?.open, true)
        XCTAssertEqual(a.first?.found, false)
    }

    /// Same app, two paths: Icons still has yesterday's place, Radar just saw the new one.
    func testAMovedAppDoesNotShowUpTwice() {
        let feed = Agent(id: "mine", name: "Kiro", app: "Kiro")
        let filled = Known.fill([feed], with: [app("kiro", true, path: "/B/kiro.app")]) { _ in "/A/kiro.app" }
        XCTAssertEqual(filled.map(\.id), ["mine"], "path drifted, so the same app must not get a second line: \(filled.map(\.id))")
    }

    /// The feed already uses the known id. A stale path must not hide that the app is open.
    func testTheSameIdStillLearnsThatTheAppIsOpenWhenThePathMoved() {
        let filled = Known.fill([Agent(id: "kiro", name: "Kiro", app: "Kiro")], with: [app("kiro", true, path: "/B/kiro.app")]) { _ in "/A/kiro.app" }
        XCTAssertEqual(filled.count, 1)
        XCTAssertEqual(filled.first?.open, true, "same id, path drifted, open flag was dropped")
    }

    /// docs/feeds.md: app is optional. Without it the known line is suppressed by id, and nobody writes open.
    func testAFeedWithoutAnAppStillHearsThatTheKnownAppIsOpen() {
        let filled = Known.fill([Agent(id: "kiro", name: "Kiro")], with: [app("kiro", true)]) { _ in nil }
        XCTAssertEqual(filled.map(\.id), ["kiro"])
        XCTAssertEqual(filled.first?.open, true, "feed has no app, so fill never copies the open flag")
    }

    /// With no app and an id of its own, nothing ties the feed to Kiro. Two lines is better than hiding the wrong app.
    func testAFeedWithoutAnAppAndADifferentIdIsNotTakenForTheKnownApp() {
        let filled = Known.fill([Agent(id: "mine", name: "Kiro")], with: [app("kiro", true)]) { _ in nil }
        XCTAssertEqual(filled.map(\.id), ["mine", "kiro"])
    }

    func testClosedFoundAppsHaveNothingForTheWidgetLine() {
        var closed = Agent(id: "kiro", name: "Kiro"); closed.blind = true; closed.found = true; closed.open = false
        var open = Agent(id: "jan", name: "Jan"); open.blind = true; open.found = true; open.open = true
        XCTAssertEqual(Snapshot([closed]).crew[0].line, say("Not open", "未打开"))
        XCTAssertEqual(Snapshot([open]).crew[0].line, say("App open", "已打开"))
    }

    func testFillDoesNotDropCreditsFromTheEnd() {
        var c = Agent(id: "loose", name: "Credits"); c.credits = [Credit("a", "1")]
        var doubao = Agent(id: "doubao", name: "豆包", app: "DoubaoWork"); doubao.blind = true
        let filled = Known.fill([doubao, c], with: [app("doubao", false, path: "/A/doubao.app"), app("kiro", false)]) { $0.id == "doubao" ? "/A/doubao.app" : nil }
        XCTAssertEqual(filled.map(\.id), ["doubao", "kiro", "loose"])
        XCTAssertEqual(filled.first?.open, false)
    }

    func testStartKeepsTheFolderNameTheQueueShows() {
        let obj: [String: Any] = ["hook_event_name": "PreToolUse", "tool_name": "Bash", "session_id": "s1", "cwd": "/Users/a/Paper Garden", "tool_input": ["command": "swift build"]]
        let start = Start(try! JSONSerialization.data(withJSONObject: obj))
        XCTAssertEqual(start?.folder, "Paper Garden")
        XCTAssertEqual(start?.session, "s1")
        let empty = Start(try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": ["command": "swift build"]]))
        XCTAssertEqual(empty?.folder, "")
    }

    func testPlaceKeepsTheFolderThroughARoundTrip() {
        let p = Queue.Place(agent: "claude", session: "s", folder: "Paper Garden", what: "swift build")
        XCTAssertEqual(p.folder, "Paper Garden")
        XCTAssertEqual(p.agent, "claude")
    }
}
