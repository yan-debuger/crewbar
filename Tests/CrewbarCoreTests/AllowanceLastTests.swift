import XCTest
@testable import CrewbarCore

/// Last look at asking each program. A red test is a real miss, not a wish.
final class AllowanceLastTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-27T13:00:00Z")!

    func feed(_ id: String, left: Double, read: Date, limits: [Limit] = []) -> Agent {
        var a = Agent(id: id, name: "Mine")
        a.left = left; a.read = read; a.limits = limits
        return a
    }

    // MARK: last round, now supposed to be closed

    func testReadingGivesEachLimitItsPlace() {
        let r = Reading([Limit("5 hours", 0.5, resets: nil), Limit("5 hours", 0.5, resets: nil), Limit("Week", 0.2, resets: nil)], at: now)
        XCTAssertEqual(r.limits.map(\.id), ["0", "1", "2"])
        XCTAssertEqual(Set(r.limits.map(\.id)).count, 3)
    }

    func testFillKeepsThosePlaces() {
        let r = Reading([Limit("5 hours", 0.5, resets: nil), Limit("5 hours", 0.2, resets: nil)], at: now)
        let got = Reading.fill([], with: ["antigravity": r])[0]
        XCTAssertEqual(got.limits.map(\.id), ["0", "1"])
    }



    func testFindPutsTheAppCopyAheadOfALeftover() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let leftover = home.appendingPathComponent(".local/bin/claude")
        let bundled = home.appendingPathComponent("Library/Application Support/Claude/claude-code/2.1.358/hash/claude.app/Contents/MacOS/claude")
        for u in [leftover, bundled] {
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: u.path, contents: Data(), attributes: [.posixPermissions: 0o755])
        }
        let tool = Tool.all.first { $0.id == "claude" }!
        XCTAssertEqual(tool.find(in: Tool.places(home: home.path), also: [bundled.path]), bundled.path)
        XCTAssertEqual(tool.every(in: Tool.places(home: home.path), also: []).first, leftover.path, "without also, PATH is all find can see")
    }

    // MARK: parsers that still have to hold

    func testCodexUsedPercentAsDoubleAndMissingLimitIdDoesNotDropTheMainWindows() throws {
        let out = Data(#"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":41.5,"windowDurationMins":10080,"resetsAt":1798700000},"secondary":{"usedPercent":10,"windowDurationMins":300}},"rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":41.5,"windowDurationMins":10080}}}}}"#.utf8)
        let r = try XCTUnwrap(Reading.codex(out, at: now))
        print("CODEX_NO_LIMITID \(r.limits.map { "\($0.id) \($0.name) \($0.left) main=\($0.main)" })")
        XCTAssertEqual(r.limits.filter(\.main).count, 2, "the plan's own two windows stay main even when limitId is missing")
        XCTAssertEqual(r.limits.count, 2, "without limitId the same weekly window must not come back as a side row")
        XCTAssertEqual(r.limits.filter(\.main).map(\.left)[0], 0.585, accuracy: 0.001)
    }

    func testCodexLiveShapeKeepsOneWeeklyRow() throws {
        let out = Data(#"{"id":2,"result":{"rateLimits":{"limitId":"codex","limitName":null,"primary":{"usedPercent":37,"windowDurationMins":10080,"resetsAt":1798929209},"secondary":null},"rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":37,"windowDurationMins":10080,"resetsAt":1798929209},"secondary":null}}}}"#.utf8)
        let r = try XCTUnwrap(Reading.codex(out, at: now))
        XCTAssertEqual(r.limits.count, 1)
        XCTAssertEqual(r.limits[0].left, 0.63, accuracy: 0.001)
        XCTAssertTrue(r.limits[0].main)
    }

    func testCodexSideLimitWithoutANameUsesTheId() throws {
        let out = Data(#"{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":10,"windowDurationMins":10080}},"rateLimitsByLimitId":{"spark":{"primary":{"usedPercent":100,"windowDurationMins":300}}}}}"#.utf8)
        let r = try XCTUnwrap(Reading.codex(out, at: now))
        XCTAssertEqual(r.limits.count, 2)
        XCTAssertTrue(r.limits[1].name.hasPrefix("spark"))
        XCTAssertFalse(r.limits[1].main)
    }

    func testAntigravityOffsetResetAndIntegerFraction() throws {
        let json = #"{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":1,"reset_time":"2026-12-30T10:00:00+00:00"},{"window":"5h","remaining_fraction":0,"reset_time":"2026-12-27T15:00:00.250+00:00"}]}]}"#
        let r = try XCTUnwrap(Reading.antigravity(Data(json.utf8), at: now))
        XCTAssertEqual(r.limits.map(\.left), [1, 0])
        XCTAssertEqual(r.limits[0].resets, ISO8601DateFormatter().date(from: "2026-12-30T10:00:00Z"))
        XCTAssertNotNil(r.limits[1].resets)
        XCTAssertEqual(r.limits.map(\.id), ["0", "1"])
    }

    func testAntigravityGuestGroupIsNotMain() throws {
        let json = #"{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.4}]},{"name":"Claude and GPT models","buckets":[{"window":"5h","remaining_fraction":0.1}]}]}}}"#
        let r = try XCTUnwrap(Reading.antigravity(Data(json.utf8), at: now))
        XCTAssertEqual(r.limits.map(\.main), [true, false])
        XCTAssertEqual(Reading.fill([], with: ["antigravity": r])[0].left ?? -1, 0.4, accuracy: 0.001)
    }

    func testClaudeWithoutAResetStillReadsThePercent() throws {
        let data = try JSONSerialization.data(withJSONObject: ["result": "Current session: 12% used\nCurrent week (all models): 54% used"])
        let r = try XCTUnwrap(Reading.claude(data, at: now))
        XCTAssertEqual(r.limits.count, 2)
        XCTAssertNil(r.limits[0].resets)
        XCTAssertEqual(r.limits[1].left, 0.46, accuracy: 0.001)
        XCTAssertEqual(r.limits.map(\.id), ["0", "1"])
    }

    func testClaudeFableWeekIsNotMain() throws {
        let text = "Current session: 12% used · resets 4:30pm (America/New_York)\nCurrent week (all models): 54% used · resets Dec 28 at 4pm (America/New_York)\nCurrent week (Fable): 4% used · resets Jan 2 at 4pm (America/New_York)"
        let data = try JSONSerialization.data(withJSONObject: ["result": text])
        let r = try XCTUnwrap(Reading.claude(data, at: now))
        XCTAssertEqual(r.limits.map(\.main), [true, true, false])
        XCTAssertEqual(Reading.fill([], with: ["claude": r])[0].left ?? -1, 0.46, accuracy: 0.001)
    }

    func testClaudeVancouverDecemberResetIsPacificStandard() throws {
        let text = "Current week (all models): 55% used · resets Dec 28 at 4pm (America/Vancouver)"
        let data = try JSONSerialization.data(withJSONObject: ["result": text])
        let r = try XCTUnwrap(Reading.claude(data, at: now))
        let got = try XCTUnwrap(r.limits.first?.resets)
        print("VAN_RESET \(ISO8601DateFormatter().string(from: got))")
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Vancouver")!
        XCTAssertEqual(got, c.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 16)), "4pm in Vancouver, whatever offset this Mac's timezone table gives")
    }

    func testClaudeMidnightAndNoon() throws {
        let data = try JSONSerialization.data(withJSONObject: ["result": "Current session: 12% used · resets 12:00am (America/New_York)\nCurrent week (all models): 54% used · resets 12pm (America/New_York)"])
        let r = try XCTUnwrap(Reading.claude(data, at: now))
        print("CLAUDE_NOON \(r.limits.map { $0.resets as Any })")
        XCTAssertNotNil(r.limits[0].resets)
        XCTAssertNotNil(r.limits[1].resets)
    }

    // MARK: fill, including the way a newer feed without a breakdown should behave

    func testFeedOneSecondNewerWithoutLimitsTakesTheProgram() {
        let a = feed("codex", left: 0.9, read: now)
        let said = Reading([Limit("Week", 0.3, resets: nil), Limit("5 hours", 0.1, resets: nil)], tokens: 9, at: now - 1)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.limits.map(\.left), [0.3, 0.1])
        XCTAssertEqual(got.left ?? -1, 0.1, accuracy: 0.001)
        XCTAssertEqual(got.tokens, 9)
        XCTAssertEqual(got.read, now - 1)
    }

    func testSameMomentPrefersTheProgram() {
        let a = feed("codex", left: 0.9, read: now, limits: [Limit("Week", 0.9, resets: nil)])
        let said = Reading([Limit("Week", 0.3, resets: nil)], at: now)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.left ?? -1, 0.3, accuracy: 0.001)
        XCTAssertEqual(got.limits.map(\.left), [0.3])
    }

    func testNewerFeedWithLimitsKeepsItsOwnTokensUnlessTheProgramHasSome() {
        var a = feed("codex", left: 0.9, read: now, limits: [Limit("Week", 0.9, resets: nil)])
        a.tokens = 3
        let said = Reading([Limit("Week", 0.3, resets: nil)], tokens: 11, at: now - 60)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.left, 0.9)
        XCTAssertEqual(got.limits.map(\.left), [0.9])
        XCTAssertEqual(got.tokens, 11)
    }

    func testFoundLineTakesTheProgramNameOnceItAnswers() {
        var a = Agent(id: "codex", name: "Codex", app: "com.openai.codex")
        a.blind = true; a.found = true
        let said = Reading([Limit("Week", 0.4, resets: nil)], at: now)
        let got = Reading.fill([a], with: ["codex": said])[0]
        XCTAssertEqual(got.name, "Codex")
        XCTAssertFalse(got.found)
        XCTAssertEqual(got.left ?? -1, 0.4, accuracy: 0.001)
    }

    func testFillLeavesOtherAgentsAlone() {
        var other = Agent(id: "cursor", name: "Cursor"); other.left = 0.8
        let said = Reading([Limit("Week", 0.4, resets: nil)], at: now)
        let all = Reading.fill([other], with: ["codex": said])
        XCTAssertEqual(all.map(\.id), ["cursor", "codex"])
        XCTAssertEqual(all[0].left, 0.8)
    }

    func testTightestIgnoresASideLimitUntilNothingElseIsLeft() {
        let both = Reading([Limit("Week", 0.5, resets: nil, main: true), Limit("Spark", 0.01, resets: nil, main: false)], at: now)
        var bothAgent = Agent(id: "codex", name: "Codex"); bothAgent.limits = both.limits
        XCTAssertEqual(bothAgent.tightest?.left ?? -1, 0.5, accuracy: 0.001)
        let only = Reading([Limit("Spark", 0.01, resets: nil, main: false)], at: now)
        var onlyAgent = Agent(id: "codex", name: "Codex"); onlyAgent.limits = only.limits
        XCTAssertEqual(onlyAgent.tightest?.left ?? -1, 0.01, accuracy: 0.001)
    }

    func testNonExecutableCopyIsNotFound() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let bin = home.appendingPathComponent(".local/bin/agy")
        try FileManager.default.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: bin.path, contents: Data(), attributes: [.posixPermissions: 0o644])
        XCTAssertNil(Tool.all.first { $0.id == "antigravity" }!.find(in: Tool.places(home: home.path)))
    }


    /// Same walk Asker uses for the copy that ships with Claude.app.
    private func claudeLast(home: String) -> [String] {
        let app = "\(home)/Library/Application Support/Claude/claude-code"
        func inside(_ f: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: f)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { f + "/" + $0 } }
        return inside(app).flatMap { [$0] + inside($0) }.flatMap { ["\($0)/claude.app/Contents/MacOS/claude", "\($0)/claude"] }.filter { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && !d.boolValue }
    }
}
