import XCTest
@testable import CrewbarCore

final class CreditTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws { folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }
    private func read(_ json: String) throws -> [Agent] { try Data(json.utf8).write(to: folder.appendingPathComponent("a.json")); var f = Feed(); return f.agents(in: folder) }

    func testSoonestFirstAndLapsedGone() throws {
        let now = Date().timeIntervalSince1970
        let a = try XCTUnwrap(read(#"{"id":"x","name":"X","credits":[{"name":"Open","left":"free"},{"name":"Late","left":"$5","ends":\#(now + 9000)},{"name":"Gone","left":"$9","ends":\#(now - 5)},{"name":"Soon","left":"$1","ends":\#(now + 60)}]}"#).first)
        XCTAssertEqual(a.credits.map(\.name), ["Soon", "Late", "Open"])
        XCTAssertFalse(a.blind); XCTAssertTrue(a.loose)
    }
    func testAnAgentThatAlsoWorksIsNotLoose() throws {
        let a = try XCTUnwrap(read(#"{"id":"x","name":"X","left":40,"jobs":[],"credits":[{"name":"Gift","left":"$5"}]}"#).first)
        XCTAssertFalse(a.loose); XCTAssertEqual(a.credits.count, 1)
    }
    func testNoCreditsIsAsBefore() throws { XCTAssertTrue(try XCTUnwrap(read(#"{"id":"x","name":"X"}"#).first).blind) }
    func testOnePointIsNews() {
        var a = Agent(id: "x", name: "X"); a.left = 0.63; let was = Snapshot([a]).gist; a.left = 0.62
        XCTAssertNotEqual(Snapshot([a]).gist, was)
    }
    func testWorkUsageOrClaudeKeepsItInTheWidget() {
        let c = Credit("Gift", "$5")
        var a = Agent(id: "x", name: "X"); a.credits = [c]; XCTAssertTrue(a.loose)
        a.jobs = [Job(id: "1", project: "P", step: "S", since: Date())]; XCTAssertFalse(a.loose)
        a.jobs = []; a.today = [Share("P", 1)]; XCTAssertFalse(a.loose)
        var b = Agent(id: "claude", name: "Claude Code"); b.credits = [c]; XCTAssertFalse(b.loose)
    }
    func testANumberFromBeforeTheResetIsOver() {
        let now = Date(); var a = Agent(id: "x", name: "X"); a.left = 0.72
        a.read = now.addingTimeInterval(-600); a.resets = now.addingTimeInterval(-60); XCTAssertTrue(a.isOver(at: now))
        a.resets = now.addingTimeInterval(60); XCTAssertFalse(a.isOver(at: now))
        a.read = now.addingTimeInterval(-30000); XCTAssertTrue(a.isStale(at: now)); XCTAssertFalse(a.isOver(at: now))
    }
}
