import XCTest
@testable import CrewbarCore

/// Pick holes in asking each program for what is left. A red test is a real miss, not a wish.
final class AllowanceSignoffTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-27T13:00:00Z")!

    func testNewerFeedKeepsItsOwnLimits() {
        var a = Agent(id: "codex", name: "Mine")
        a.left = 0.9; a.read = now; a.limits = [Limit("Week", 0.9, resets: nil)]
        let older = Reading([Limit("Week", 0.3, resets: nil), Limit("5 hours", 0.1, resets: nil)], at: now - 60)
        let got = Reading.fill([a], with: ["codex": older])[0]
        XCTAssertEqual(got.left, 0.9)
        XCTAssertEqual(got.limits.map(\.left), [0.9], "an older answer from the program must not replace the feed's limits")
        XCTAssertEqual(got.read, now)
    }

    func testLaterProgramReadingUpdatesLimits() {
        var a = Agent(id: "codex", name: "Mine")
        a.left = 0.9; a.read = now; a.limits = [Limit("Week", 0.9, resets: nil)]
        let newer = Reading([Limit("Week", 0.3, resets: nil)], at: now + 60)
        let got = Reading.fill([a], with: ["codex": newer])[0]
        XCTAssertEqual(got.left, 0.3)
        XCTAssertEqual(got.limits.map(\.left), [0.3])
    }

    func testFoundClaudeGetsALineBeforeAnyoneAnswers() {
        let all = Tool.fill([], with: ["claude", "codex"], running: [])
        XCTAssertTrue(all.contains { $0.id == "codex" }, "Codex on this Mac should get a line")
        XCTAssertTrue(all.contains { $0.id == "claude" }, "Claude Code on this Mac should get a line too, even before /usage answers")
    }

    func testAlsoPathIsUsedWhenPlacesMiss() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let bundled = home.appendingPathComponent("ChatGPT.app/Contents/Resources/codex")
        try FileManager.default.createDirectory(at: bundled.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: bundled.path, contents: Data(), attributes: [.posixPermissions: 0o755])
        let tool = Tool.all.first { $0.id == "codex" }!
        XCTAssertEqual(tool.find(in: [], also: [bundled.path]), bundled.path)
    }

    func testLeftoverOnPathDoesNotHideTheAppsOwnCopy() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let leftover = home.appendingPathComponent(".local/bin/codex")
        let bundled = home.appendingPathComponent("ChatGPT.app/Contents/Resources/codex")
        for u in [leftover, bundled] {
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: u.path, contents: Data(), attributes: [.posixPermissions: 0o755])
        }
        let tool = Tool.all.first { $0.id == "codex" }!
        let found = tool.find(in: Tool.places(home: home.path), also: [bundled.path])
        XCTAssertEqual(found, bundled.path, "the copy that ships with the app should win over a leftover on PATH")
    }

    func testCodexReadsWindowsLineEnds() throws {
        let body = """
        {"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":10,"windowDurationMins":10080,"resetsAt":1798700000}}}}\r
        {"id":3,"result":{"dailyUsageBuckets":[]}}\r

        """
        let out = Data(body.utf8)
        XCTAssertTrue(Reading.codexIsDone(out), "CRLF replies still count as done")
        XCTAssertEqual(try XCTUnwrap(Reading.codex(out, at: now)).limits.first?.left ?? -1, 0.9, accuracy: 0.001)
    }

    func testCodexIgnoresAWarningLine() throws {
        let mixed = """
        Codex is updating
        {"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":10,"windowDurationMins":10080}}}}
        {"id":3,"result":{"dailyUsageBuckets":[]}}
        """
        XCTAssertEqual(try XCTUnwrap(Reading.codex(Data(mixed.utf8), at: now)).limits.first?.left ?? -1, 0.9, accuracy: 0.001)
    }

    func testCodexRateLimitsAloneStillCount() throws {
        let out = Data(#"{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":10,"windowDurationMins":10080}}}}"#.utf8)
        XCTAssertFalse(Reading.codexIsDone(out))
        XCTAssertEqual(try XCTUnwrap(Reading.codex(out, at: now)).limits.first?.left ?? -1, 0.9, accuracy: 0.001)
        XCTAssertNil(Reading.codex(out, at: now)?.tokens)
    }

    func testAntigravityReadsFractionalResetTimes() throws {
        let json = #"{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.5,"reset_time":"2026-12-30T10:00:00.000Z"}]}]}"#
        let r = try XCTUnwrap(Reading.antigravity(Data(json.utf8), at: now))
        XCTAssertEqual(r.limits.first?.left ?? -1, 0.5, accuracy: 0.001)
        XCTAssertEqual(r.limits.first?.resets, ISO8601DateFormatter().date(from: "2026-12-30T10:00:00Z"))
    }

    func testClaudeReadsUppercasePMAndASpace() throws {
        let text = "Current session: 12% used · resets 4:30 PM (America/New_York)\nCurrent week (all models): 54% used · resets Dec 28 at 4 PM (America/New_York)"
        let data = try JSONSerialization.data(withJSONObject: ["result": text])
        let r = try XCTUnwrap(Reading.claude(data, at: now))
        XCTAssertEqual(r.limits.count, 2)
        XCTAssertNotNil(r.limits[0].resets)
        XCTAssertNotNil(r.limits[1].resets)
    }

    func testTwoLimitsWithTheSameNameStayTwoRows() throws {
        let json = #"{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.5},{"window":"5h","remaining_fraction":0.2}]}]}"#
        let r = try XCTUnwrap(Reading.antigravity(Data(json.utf8), at: now))
        XCTAssertEqual(r.limits.count, 2)
        XCTAssertEqual(Set(r.limits.map(\.id)).count, 2, "the panel lists limits by name, so two 5-hour rows collapse into one")
    }

    func testLocalBinIsOnTheSearchList() {
        XCTAssertTrue(Tool.places(home: "/Users/example").contains("/Users/example/.local/bin"))
    }
}
