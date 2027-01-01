import XCTest
@testable import CrewbarCore

/// Recheck asking each program after the last round of fixes. A red test is a real miss, not a wish.
final class AllowanceRecheckTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-27T13:00:00Z")!

    func feed(_ id: String, left: Double, read: Date, limits: [Limit] = []) -> Agent {
        var a = Agent(id: id, name: "Mine")
        a.left = left; a.read = read; a.limits = limits
        return a
    }

    // MARK: last round, now supposed to be closed

    func testOlderProgramDoesNotReplaceLimitsOrLeft() {
        let a = feed("codex", left: 0.9, read: now, limits: [Limit("Week", 0.9, resets: nil)])
        let older = Reading([Limit("Week", 0.3, resets: nil), Limit("5 hours", 0.1, resets: nil)], at: now - 60)
        let got = Reading.fill([a], with: ["codex": older])[0]
        XCTAssertEqual(got.left, 0.9)
        XCTAssertEqual(got.limits.map(\.left), [0.9])
        XCTAssertEqual(got.read, now)
    }

    func testFoundClaudeGetsALine() {
        let all = Tool.fill([], with: ["claude"], running: [])
        XCTAssertEqual(all.map(\.id), ["claude"])
        XCTAssertEqual(all[0].name, "Claude Code")
    }

    func testFractionalResetAndSameNameLimits() throws {
        let json = #"{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.5,"reset_time":"2026-12-30T10:00:00.250Z"},{"window":"5h","remaining_fraction":0.5},{"window":"5h","remaining_fraction":0.2}]}]}"#
        let r = try XCTUnwrap(Reading.antigravity(Data(json.utf8), at: now))
        XCTAssertEqual(r.limits.count, 3)
        XCTAssertNotNil(r.limits[0].resets)
        XCTAssertEqual(Set(r.limits.map(\.id)).count, 3)
    }

    // MARK: feed versus program, the way publish actually calls fill

    func testFeedTwoMinutesLaterDoesNotWipeTheBreakdown() {
        let a = feed("codex", left: 0.9, read: now)
        let said = Reading([Limit("Week", 0.3, resets: nil), Limit("5 hours", 0.1, resets: nil)], at: now - 120)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.limits.map(\.left), [0.3, 0.1], "a feed that is only two minutes newer must not wipe the program's limits")
        XCTAssertEqual(got.left ?? -1, 0.1, accuracy: 0.001)
        XCTAssertEqual(got.read, now - 120)
    }

    func testFeedTwentyMinutesLaterStillUsesTheProgram() {
        let a = feed("codex", left: 0.9, read: now)
        let said = Reading([Limit("Week", 0.4, resets: nil)], at: now - 1200)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.left ?? -1, 0.4, accuracy: 0.001)
        XCTAssertEqual(got.limits.map(\.left), [0.4])
    }

    func testFeedThirtyOneMinutesLaterKeepsTheFeed() {
        let a = feed("codex", left: 0.9, read: now)
        let said = Reading([Limit("Week", 0.4, resets: nil), Limit("5 hours", 0.2, resets: nil)], at: now - 1860)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.left, 0.9)
        XCTAssertTrue(got.limits.isEmpty, "once the program has been quiet for half an hour the feed stands, even if that means no breakdown")
        XCTAssertEqual(got.read, now)
    }

    func testFeedExactlyHalfAnHourLaterStillUsesTheProgram() {
        let a = feed("codex", left: 0.9, read: now)
        let said = Reading([Limit("Week", 0.4, resets: nil)], at: now - 1800)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.left ?? -1, 0.4, accuracy: 0.001, "half an hour on the dot is not yet 'much later'")
    }

    func testProgramNewerThanTheFeedUpdatesEverything() {
        let a = feed("codex", left: 0.9, read: now)
        let said = Reading([Limit("Week", 0.2, resets: nil)], tokens: 12, at: now + 30)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.left ?? -1, 0.2, accuracy: 0.001)
        XCTAssertEqual(got.tokens, 12)
        XCTAssertEqual(got.read, now + 30)
    }

    func testFeedWithoutAReadTimeTakesTheProgram() {
        var a = Agent(id: "codex", name: "Mine"); a.left = 0.9
        let said = Reading([Limit("Week", 0.2, resets: nil)], at: now)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.left ?? -1, 0.2, accuracy: 0.001)
        XCTAssertEqual(got.limits.count, 1)
    }

    // MARK: leftover holes

    func testTwoIdenticalLimitsStayTwoRows() throws {
        let json = #"{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.5},{"window":"5h","remaining_fraction":0.5}]}]}"#
        let r = try XCTUnwrap(Reading.antigravity(Data(json.utf8), at: now))
        XCTAssertEqual(r.limits.count, 2)
        XCTAssertEqual(Set(r.limits.map(\.id)).count, 2, "same name, same left, no reset: the panel lists by id, so one row vanishes")
    }

    func testFindWithoutAlsoMissesACopyThatOnlyLivesInTheApp() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".local/bin"), withIntermediateDirectories: true)
        let bundled = home.appendingPathComponent("ChatGPT.app/Contents/Resources/codex-cli/bin/codex")
        try FileManager.default.createDirectory(at: bundled.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: bundled.path, contents: Data(), attributes: [.posixPermissions: 0o755])
        let tool = Tool.all.first { $0.id == "codex" }!
        XCTAssertNil(tool.find(in: Tool.places(home: home.path)), "places alone do not see the app copy")
        XCTAssertEqual(tool.find(in: Tool.places(home: home.path), also: [bundled.path]), bundled.path)
    }

    func testClaudePlacesDoNotIncludeTheAppSupportCopy() {
        let home = "/Users/example"
        let places = Tool.places(home: home)
        XCTAssertFalse(places.contains { $0.contains("Application Support/Claude") })
        XCTAssertNil(Tool.all.first { $0.id == "claude" }!.find(in: places, also: []))
    }

    func testCodexIntegerPercentsAndMissingSecondary() throws {
        let out = Data(#"{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":0,"windowDurationMins":300,"resetsAt":1798700000},"secondary":{"usedPercent":100,"windowDurationMins":10080}}}}"#.utf8)
        let r = try XCTUnwrap(Reading.codex(out, at: now))
        XCTAssertEqual(r.limits.map(\.left), [1, 0])
        XCTAssertEqual(r.limits.map(\.main), [true, true])
    }

    func testAntigravityWholeSecondResetStillReads() throws {
        let json = #"{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.25,"reset_time":"2026-12-27T15:00:00Z"}]}]}"#
        let r = try XCTUnwrap(Reading.antigravity(Data(json.utf8), at: now))
        XCTAssertEqual(r.limits.first?.resets, ISO8601DateFormatter().date(from: "2026-12-27T15:00:00Z"))
    }

    func testClaudeUsageWithWindowsLineEnds() throws {
        let text = "Current session: 12% used · resets 4:30pm (America/New_York)\r\nCurrent week (all models): 54% used · resets Dec 28 at 4pm (America/New_York)\r\n"
        let data = try JSONSerialization.data(withJSONObject: ["result": text])
        let r = try XCTUnwrap(Reading.claude(data, at: now))
        XCTAssertEqual(r.limits.count, 2)
        XCTAssertEqual(r.limits[1].left, 0.46, accuracy: 0.001)
    }

    func testSideLimitDoesNotPaintTheRingEmpty() {
        let r = Reading([Limit("Week", 0.59, resets: nil, main: true), Limit("Spark, 5 hours", 0, resets: nil, main: false)], at: now)
        XCTAssertEqual(Reading.fill([], with: ["codex": r])[0].left ?? -1, 0.59, accuracy: 0.001)
    }

    func testUnknownProgramIdIsIgnored() {
        let r = Reading([Limit("Week", 0.2, resets: nil)], at: now)
        XCTAssertTrue(Reading.fill([], with: ["no-such-agent": r]).isEmpty)
    }


    func testFillAddsALineWhenNobodyWroteAFeed() {
        let r = Reading([Limit("Week", 0.5, resets: nil)], at: now)
        let all = Reading.fill([], with: ["codex": r, "claude": r])
        XCTAssertEqual(all.map(\.id), ["claude", "codex"])
        XCTAssertTrue(all.allSatisfy(\.blind))
    }
}
