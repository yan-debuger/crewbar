import XCTest
@testable import CrewbarCore

/// Replies are made up. They have the shape the programs answer in.
final class AllowanceTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-27T13:00:00Z")!
    let codex = #"""
    {"id":1,"result":{"userAgent":"x"}}
    {"method":"remoteControl/status/changed","params":{}}
    {"id":3,"result":{"summary":{"lifetimeTokens":9},"dailyUsageBuckets":[{"startDate":"2026-12-26","tokens":5},{"startDate":"DAY","tokens":714079008}]}}
    {"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":41,"windowDurationMins":10080,"resetsAt":1798700000},"secondary":null},"rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":41,"windowDurationMins":10080}},"spark":{"limitName":"Spark","primary":{"usedPercent":100,"windowDurationMins":300,"resetsAt":1798380000}}}}}

    """#
    var day: String { let c = Calendar.current.dateComponents([.year, .month, .day], from: now); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }

    func testCodex() throws {
        let out = Data(codex.replacingOccurrences(of: "DAY", with: day).utf8), r = try XCTUnwrap(Reading.codex(out, at: now))
        XCTAssertTrue(Reading.codexIsDone(out)); XCTAssertEqual(r.tokens, 714_079_008); XCTAssertEqual(r.limits.count, 2)
        XCTAssertEqual(r.limits[0].left, 0.59, accuracy: 0.001); XCTAssertTrue(r.limits[0].main); XCTAssertEqual(r.limits[0].resets, Date(timeIntervalSince1970: 1_798_700_000))
        XCTAssertEqual(r.limits[1].left, 0); XCTAssertFalse(r.limits[1].main); XCTAssertTrue(r.limits[1].name.hasPrefix("Spark"))
        let a = Reading.fill([], with: ["codex": r])[0]
        XCTAssertEqual(a.left ?? 0, 0.59, accuracy: 0.001, "a side limit that ran out is not the agent running out")
    }
    func testHalfAnAnswer() {
        let lines = codex.split(separator: "\n")
        XCTAssertFalse(Reading.codexIsDone(Data(lines[0].utf8))); XCTAssertFalse(Reading.codexIsDone(Data(lines[0...2].joined(separator: "\n").utf8)))
        XCTAssertNil(Reading.codex(Data(#"{"id":2,"error":{"message":"not signed in"}}"#.utf8)))
        for junk in ["", "{", "[]", "null", "Please sign in"] { let d = Data(junk.utf8); XCTAssertNil(Reading.codex(d)); XCTAssertNil(Reading.claude(d)); XCTAssertNil(Reading.antigravity(d)) }
    }
    func testAntigravity() throws {
        let r = try XCTUnwrap(Reading.antigravity(Data(#"{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"a","window":"weekly","remaining_fraction":0.5,"reset_time":"2026-12-30T10:00:00Z"},{"id":"b","window":"5h","remaining_fraction":0.25,"reset_time":"2026-12-27T15:00:00Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"c","window":"5h","remaining_fraction":0}]}]}}}"#.utf8), at: now))
        XCTAssertEqual(r.limits.map(\.left), [0.5, 0.25, 0]); XCTAssertEqual(r.limits.map(\.main), [true, true, false]); XCTAssertTrue(r.limits[0].name.hasPrefix("Gemini"))
        XCTAssertEqual(Reading.fill([], with: ["antigravity": r])[0].left, 0.25, "whichever stops you first")
    }
    func testClaude() throws {
        let text = "You are using your subscription\\n\\nCurrent session: 12% used · resets 4:30pm (America/Vancouver)\\nCurrent week (all models): 54% used · day 6 of 7 · resets Dec 28 at 4pm (America/Vancouver)\\nCurrent week (Fable): 4% used · resets Jan 2 at 4pm (America/Vancouver)\\nWhat uses it: 71% of your usage was in long sessions"
        let r = try XCTUnwrap(Reading.claude(Data(#"{"type":"result","result":"\#(text.replacingOccurrences(of: "Vancouver", with: "New_York"))"}"#.utf8), at: now)), iso = ISO8601DateFormatter()
        XCTAssertEqual(r.limits.count, 3); XCTAssertEqual(r.limits.map(\.main), [true, true, false])
        XCTAssertEqual(r.limits[1].left, 0.46, accuracy: 0.001)
        XCTAssertEqual(r.limits.map(\.resets), ["2026-12-27T21:30:00Z", "2026-12-28T21:00:00Z", "2027-01-02T21:00:00Z"].map(iso.date))
        XCTAssertEqual(Reading.claude(Data(#"{"result":"Current week (all models): 3% used"}"#.utf8))?.limits.first?.left ?? 0, 0.97, accuracy: 0.001)
    }
    func testTheLaterReadingCounts() {
        var a = Agent(id: "codex", name: "Mine"); a.left = 0.9; a.read = now
        let r = { (t: Date) in Reading([Limit("Week", 0.3, resets: nil)], at: t) }
        XCTAssertEqual(Reading.fill([a], with: ["codex": r(now - 60)])[0].left, 0.3, "a minute apart is the same moment"); XCTAssertEqual(Reading.fill([a], with: ["codex": r(now - 3600)])[0].left, 0.9)
        let b = Reading.fill([a], with: ["codex": r(now + 60)]); XCTAssertEqual(b.count, 1); XCTAssertEqual(b[0].left, 0.3); XCTAssertEqual(b[0].name, "Mine")
        XCTAssertEqual(Reading.fill([a], with: [:]), [a])
    }
    func testFindsPrograms() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? FileManager.default.removeItem(at: home) }
        for (p, x) in [(".nvm/versions/node/v9.1.0/bin/codex", 0o755), (".nvm/versions/node/v24.2.0/bin/codex", 0o755), (".local/bin/agy", 0o644)] {
            let u = home.appendingPathComponent(p); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: u.path, contents: Data(), attributes: [.posixPermissions: x])
        }
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".local/bin/amp"), withIntermediateDirectories: true)
        let places = Tool.places(home: home.path).filter { $0.hasPrefix(home.path) }, f = { (c: String) in Tool.all.first { $0.command == c }!.find(in: places) }
        XCTAssertEqual(f("codex"), home.path + "/.nvm/versions/node/v24.2.0/bin/codex", "newest first"); XCTAssertNil(f("agy"), "not a program"); XCTAssertNil(f("amp"), "a folder")
    }
    func testToolsGetALineOfTheirOwn() {
        var loose = Agent(id: "loose", name: "Credits"); loose.credits = [Credit("a", "1")]
        var app = Agent(id: "opencode", name: "OpenCode"); app.open = false
        let all = Tool.fill([app, loose], with: ["opencode", "gemini-cli", "claude"], running: ["opencode"])
        XCTAssertEqual(all.map(\.id), ["claude", "opencode", "gemini-cli", "loose"]); XCTAssertEqual(all.map(\.open), [false, true, false, nil])
    }
    /// Looking there would make macOS ask you for permission, for nothing you did.
    func testStaysOutOfYourDocuments() throws {
        let fm = FileManager.default, home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath().path; defer { try? fm.removeItem(atPath: home) }
        for d in ["Desktop/t", "Documents/dot/bin", ".local/bin", "Library/Mobile Documents"] { try fm.createDirectory(atPath: "\(home)/\(d)", withIntermediateDirectories: true) }
        for f in ["Desktop/t/agy", "Documents/dot/bin/codex", ".local/bin/amp"] { fm.createFile(atPath: "\(home)/\(f)", contents: Data(), attributes: [.posixPermissions: 0o755]) }
        try fm.createSymbolicLink(atPath: "\(home)/.local/bin/agy", withDestinationPath: "../../Desktop/t/agy")
        try fm.createSymbolicLink(atPath: "\(home)/bin", withDestinationPath: "\(home)/Documents/dot/bin")
        try fm.createSymbolicLink(atPath: "\(home)/loop", withDestinationPath: "loop")
        let q = { (p: String) in Tool.quiet(p.replacingOccurrences(of: "~", with: home), home: home) }
        for p in ["~/.local/bin/agy", "~/bin/codex", "~/Desktop/t/agy", "~/desktop/t", "~/Library/Mobile Documents/x", "~/x/../Documents/y", "/Volumes/USB/bin/codex", "/System/Volumes/Data~/Desktop/t", "~/loop/x"] { XCTAssertFalse(q(p), p) }
        for p in ["~/.local/bin/amp", "~/.local/bin/none", "/opt/homebrew/bin/codex", "~/DesktopTools/x"] { XCTAssertTrue(q(p), p) }
        let f = { (c: String) in Tool.all.first { $0.command == c }!.every(in: ["\(home)/.local/bin", "\(home)/bin"], home: home) }
        XCTAssertEqual(f("agy"), []); XCTAssertEqual(f("codex"), []); XCTAssertEqual(f("amp"), ["\(home)/.local/bin/amp"])
    }
    func testAmounts() {
        XCTAssertEqual([950, 48_200_000, 999_600, 1_216_173_755].map(amount), say("en", "zh") == "zh" ? ["950", "4820 万", "100 万", "12 亿"] : ["950", "48M", "1M", "1.2B"])
    }
}
