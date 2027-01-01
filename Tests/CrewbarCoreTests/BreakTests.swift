import Darwin
import XCTest
@testable import CrewbarCore

/// Destructive cases that happen in real Claude Code use. Data is made up; nothing reads ~/.claude.
final class BreakTests: XCTestCase {
    var root: URL!, feed = Feed()
    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: root.appendingPathComponent("-w-app"), withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    var file: String { ClaudeLog.real(root).appendingPathComponent("-w-app/s1.jsonl").path }
    func line(_ kind: String, _ content: Any, id: String = "m1", stop: String? = nil, out: Int = 1_000, at: Date = Date(), session: String? = nil) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var m: [String: Any] = ["content": content, "id": id, "model": "claude-opus-5-6"]
        if kind == "assistant" { m["usage"] = ["output_tokens": out] }
        if let stop { m["stop_reason"] = stop }
        var obj: [String: Any] = ["type": kind, "timestamp": f.string(from: at), "cwd": "/w/app/sub", "message": m]
        if let session { obj["sessionId"] = session }
        return String(decoding: try! JSONSerialization.data(withJSONObject: obj), as: UTF8.self) + "\n"
    }
    func add(_ s: String, to path: String? = nil) {
        let p = path ?? file
        if !FileManager.default.fileExists(atPath: p) { FileManager.default.createFile(atPath: p, contents: nil) }
        let h = FileHandle(forWritingAtPath: p)!; h.seekToEndOfFile(); h.write(Data(s.utf8)); try! h.close()
    }
    func tool(_ name: String, id: String? = nil, input: [String: Any] = [:]) -> [[String: Any]] {
        var b: [String: Any] = ["type": "tool_use", "name": name, "input": input]
        if let id { b["id"] = id }
        return [b]
    }
    func result(_ id: String, _ content: String = "ok") -> [[String: Any]] {
        [["type": "tool_result", "tool_use_id": id, "content": content]]
    }
    func inode(_ path: String) -> UInt64 {
        var s = stat(); return stat(path, &s) == 0 ? UInt64(s.st_ino) : 0
    }
    /// Truncate in place so the inode stays the same, then write new bytes. Claude Code compact / rewrite can do this.
    func overwrite(_ s: String) {
        let h = FileHandle(forWritingAtPath: file)!
        h.truncateFile(atOffset: 0)
        h.write(Data(s.utf8))
        try! h.close()
    }
    func noon() -> Date { Calendar.current.startOfDay(for: Date()) + 12 * 3600 }

    func testHalfLineDoesNotInventAState() {
        let log = ClaudeLog(root: root), whole = line("assistant", tool("AskUserQuestion", id: "q1"))
        add(String(whole.prefix(40)))
        log.start()
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
        add(String(whole.dropFirst(40)))
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testHalfLineSplitInsideAChineseCharacter() {
        let log = ClaudeLog(root: root)
        let whole = line("assistant", [["type": "text", "text": "正在改文件"]], stop: "tool_use")
        let bytes = Array(whole.utf8)
        let cut = bytes.firstIndex(of: "正".utf8.first!)! + 1
        add(String(decoding: bytes[..<cut], as: UTF8.self))
        log.start()
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
        add(String(decoding: bytes[cut...], as: UTF8.self))
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testTruncateThenRewriteShorterIsReadAgain() {
        let log = ClaudeLog(root: root)
        add(line("assistant", tool("Read", id: "r1")) + line("assistant", tool("Read", id: "r2"), id: "m2"))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        let before = inode(file)
        overwrite(line("assistant", tool("AskUserQuestion", id: "q9"), id: "m9"))
        XCTAssertEqual(inode(file), before)
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testTruncateThenRewriteLongerSameInodeIsReadAgain() {
        let log = ClaudeLog(root: root)
        add(line("assistant", tool("Read", id: "r1")))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        let before = inode(file)
        let oldSize = (try! Data(contentsOf: URL(fileURLWithPath: file))).count
        let rewritten = line("assistant", tool("AskUserQuestion", id: "q9", input: ["pad": String(repeating: "p", count: oldSize + 80)]), id: "m9")
        XCTAssertGreaterThan(rewritten.utf8.count, oldSize)
        overwrite(rewritten)
        XCTAssertEqual(inode(file), before)
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testEmptyRewriteDoesNotLeaveAGhostJob() {
        let log = ClaudeLog(root: root)
        add(line("assistant", tool("Bash", id: "b1")))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.count, 1)
        overwrite("")
        log.read(file)
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }

    func testClockGoingBackAnHourKeepsTheJob() {
        var now = noon()
        let log = ClaudeLog(root: root) { now }
        add(line("assistant", tool("Bash", id: "b1"), at: now))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        now -= 3600
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testClockGoingBackPastMidnightDoesNotDropAFreshQuestion() {
        var now = Calendar.current.startOfDay(for: Date()) + 30 * 60   // 00:30
        let log = ClaudeLog(root: root) { now }
        add(line("assistant", tool("AskUserQuestion", id: "q1"), at: now))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
        now -= 3600
        let jobs = log.snapshot().jobs
        XCTAssertEqual(jobs.map(\.state), [.asking])
    }

    func testResumeWithANewSessionIdShowsTheNewOneOnly() throws {
        let folder = root.appendingPathComponent("live")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = ClaudeLog(root: root), t = Date() - 30
        add(line("assistant", tool("Bash", id: "b1"), at: t, session: "s1"))
        log.start()
        let note = folder.appendingPathComponent("\(getpid()).json")
        func writeLive(_ sid: String) throws {
            try JSONSerialization.data(withJSONObject: [
                "pid": getpid(), "sessionId": sid, "startedAt": Date().timeIntervalSince1970 * 1000, "status": "busy"
            ]).write(to: note)
        }
        try writeLive("s1"); log.meet(folder)
        XCTAssertEqual(log.snapshot().jobs.map(\.id), ["s1"])

        let s2 = ClaudeLog.real(root).appendingPathComponent("-w-app/s2.jsonl").path
        add(line("assistant", tool("Read", id: "r2"), id: "m2", at: t + 10, session: "s2"), to: s2)
        try writeLive("s2")
        log.start(); log.meet(folder)
        XCTAssertEqual(log.snapshot().jobs.map(\.id), ["s2"])
    }

    func testResumeKeepsTheSameLogWhenOnlyThePidChanges() throws {
        let folder = root.appendingPathComponent("live")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = ClaudeLog(root: root)
        add(line("assistant", tool("Bash", id: "b1")))
        log.start()
        try JSONSerialization.data(withJSONObject: [
            "pid": 99_999_999, "sessionId": "s1", "startedAt": 1000, "status": "busy"
        ]).write(to: folder.appendingPathComponent("old.json"))
        log.meet(folder)
        XCTAssertTrue(log.snapshot().jobs.isEmpty)

        try FileManager.default.removeItem(at: folder.appendingPathComponent("old.json"))
        try JSONSerialization.data(withJSONObject: [
            "pid": getpid(), "sessionId": "s1", "startedAt": Date().timeIntervalSince1970 * 1000, "status": "busy"
        ]).write(to: folder.appendingPathComponent("\(getpid()).json"))
        log.meet(folder)
        XCTAssertEqual(log.snapshot().jobs.map(\.id), ["s1"])
    }

    func testParallelToolsReturningOutOfOrderStayBusyUntilTheLastOne() {
        let log = ClaudeLog(root: root), t = Date() - 20
        add(line("assistant", [
            ["type": "tool_use", "id": "a", "name": "Bash", "input": [String: Any]()],
            ["type": "tool_use", "id": "b", "name": "Read", "input": [String: Any]()]
        ], at: t))
        add(line("user", result("b"), at: t + 2))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        add(line("user", result("a"), at: t + 4))
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        add(line("assistant", [["type": "text", "text": "done"]], id: "m2", stop: "end_turn", at: t + 6))
        log.read(file)
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }

    func testAResultWithoutAnIdDoesNotClearASiblingTool() {
        let t = noon()
        var now = t + 10
        let log = ClaudeLog(root: root) { now }
        add(line("assistant", [
            ["type": "tool_use", "id": "a", "name": "Bash", "input": [String: Any]()],
            ["type": "tool_use", "id": "b", "name": "Read", "input": [String: Any]()]
        ], at: t))
        add(line("user", [["type": "tool_result", "content": "oops"]], at: t + 1))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        now = t + 30 * 60
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testNestedHelperKeepsTheMainJobVisible() throws {
        let log = ClaudeLog(root: root), t = Date() - 40
        let outer = ClaudeLog.real(root).appendingPathComponent("-w-app/s1/subagents/h1.jsonl")
        let inner = ClaudeLog.real(root).appendingPathComponent("-w-app/s1/subagents/h1/subagents/h2.jsonl")
        try FileManager.default.createDirectory(at: inner.deletingLastPathComponent(), withIntermediateDirectories: true)
        add(line("assistant", tool("Agent", id: "ag"), at: t))
        add(line("assistant", [["type": "text", "text": "ok"]], id: "m2", stop: "end_turn", at: t + 1))
        try Data(line("assistant", tool("Agent", id: "ag2"), id: "h1", at: t + 2).utf8).write(to: outer)
        try Data(line("assistant", tool("Bash", id: "hb"), id: "h2", at: t + 3).utf8).write(to: inner)
        var outerText = try String(contentsOf: outer, encoding: .utf8)
        outerText += line("assistant", tool("SubagentHandback", id: "back1"), id: "h1c", at: t + 5)
        try Data(outerText.utf8).write(to: outer)
        log.start()
        let jobs = log.snapshot().jobs
        XCTAssertEqual(jobs.count, 1)
        XCTAssertEqual(jobs.first?.state, .working)
        XCTAssertTrue(jobs.first?.step.contains("1") == true || jobs.first?.step.contains("helper") == true || jobs.first?.step.contains("帮手") == true)
    }

    func testTwoSiblingHelpersAreCountedSeparately() throws {
        let log = ClaudeLog(root: root), t = Date() - 20
        let a = ClaudeLog.real(root).appendingPathComponent("-w-app/s1/subagents/ha.jsonl")
        let b = ClaudeLog.real(root).appendingPathComponent("-w-app/s1/subagents/hb.jsonl")
        try FileManager.default.createDirectory(at: a.deletingLastPathComponent(), withIntermediateDirectories: true)
        add(line("assistant", [["type": "text", "text": "ok"]], stop: "end_turn", at: t))
        try Data(line("assistant", tool("Bash", id: "a1"), id: "ha", at: t + 1).utf8).write(to: a)
        try Data(line("assistant", tool("Read", id: "b1"), id: "hb", at: t + 1).utf8).write(to: b)
        log.start()
        XCTAssertEqual(log.snapshot().jobs.first?.step, Step.left(2))
    }

    func testLogAheadOfTheLiveNoteStillShowsWork() throws {
        let folder = root.appendingPathComponent("live")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = ClaudeLog(root: root)
        add(line("assistant", tool("Bash", id: "b1")))
        log.start()
        log.meet(folder)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testLiveWaitingBeatsAStaleWorkingLog() throws {
        let folder = root.appendingPathComponent("live")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = ClaudeLog(root: root), t = Date() - 15
        add(line("assistant", tool("Bash", id: "b1"), at: t))
        log.start()
        try JSONSerialization.data(withJSONObject: [
            "pid": getpid(), "sessionId": "s1", "startedAt": Date().timeIntervalSince1970 * 1000,
            "status": "waiting", "waitingFor": "permission prompt",
            "statusUpdatedAt": Date().timeIntervalSince1970 * 1000
        ]).write(to: folder.appendingPathComponent("\(getpid()).json"))
        log.meet(folder)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testLiveIdleAfterTheLogWentQuietClearsTheJob() throws {
        let folder = root.appendingPathComponent("live")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = ClaudeLog(root: root), t = Date() - 20
        add(line("assistant", tool("Bash", id: "b1"), at: t))
        log.start()
        try JSONSerialization.data(withJSONObject: [
            "pid": getpid(), "sessionId": "s1", "startedAt": Date().timeIntervalSince1970 * 1000,
            "status": "idle", "statusUpdatedAt": Date().timeIntervalSince1970 * 1000
        ]).write(to: folder.appendingPathComponent("\(getpid()).json"))
        log.meet(folder)
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }

    func testQuestionInTheLogStandsWhenLiveStillSaysBusy() throws {
        let folder = root.appendingPathComponent("live")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = ClaudeLog(root: root)
        add(line("assistant", tool("AskUserQuestion", id: "q1")))
        log.start()
        try JSONSerialization.data(withJSONObject: [
            "pid": getpid(), "sessionId": "s1", "startedAt": Date().timeIntervalSince1970 * 1000, "status": "busy"
        ]).write(to: folder.appendingPathComponent("\(getpid()).json"))
        log.meet(folder)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testAVeryLongLineStillCounts() {
        let log = ClaudeLog(root: root)
        let blob = String(repeating: "x", count: 2_000_000)
        add(line("assistant", [["type": "text", "text": blob]], stop: "tool_use"))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testALongHalfLineWaitsThenCounts() {
        let log = ClaudeLog(root: root)
        let whole = line("assistant", tool("Read", id: "r1", input: ["file_path": "/" + String(repeating: "n", count: 200_000)]))
        add(String(whole.prefix(whole.count / 2)))
        log.start()
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
        add(String(whole.dropFirst(whole.count / 2)))
        log.read(file)
        XCTAssertEqual(log.snapshot().jobs.count, 1)
    }

    func testHalfWrittenFeedDoesNotMakeTheAgentVanish() throws {
        let f = root.appendingPathComponent("codex.json")
        try Data(#"{"id":"codex","name":"Codex","left":40,"jobs":[{"project":"app","state":"working"}]}"#.utf8).write(to: f)
        XCTAssertEqual(feed.agents(in: root).map(\.id), ["codex"])
        try Data(#"{"id":"codex","name":"Codex","left":40,"jobs":[{"project":"app""#.utf8).write(to: f)
        let after = feed.agents(in: root)
        XCTAssertEqual(after.map(\.id), ["codex"])
        XCTAssertEqual(after.first?.jobs.first?.project, "app")
    }

    func testBrokenFeedDoesNotWipeAGoodNeighbour() throws {
        try Data(#"{"id":"ok","name":"OK","jobs":[{"project":"p"}]}"#.utf8).write(to: root.appendingPathComponent("ok.json"))
        try Data("{".utf8).write(to: root.appendingPathComponent("bad.json"))
        XCTAssertEqual(feed.agents(in: root).map(\.id), ["ok"])
    }

    func testZeroAllowanceIsZeroNotMissing() throws {
        try Data(#"{"id":"x","name":"X","left":0}"#.utf8).write(to: root.appendingPathComponent("x.json"))
        let a = feed.agents(in: root)[0]
        XCTAssertEqual(a.left, 0)
        XCTAssertEqual(Snapshot([a]).crew[0].level(at: Date()), "0%")
    }

    func testNegativeAllowanceClampsToZero() throws {
        try Data(#"{"id":"x","name":"X","left":-15}"#.utf8).write(to: root.appendingPathComponent("x.json"))
        XCTAssertEqual(feed.agents(in: root)[0].left, 0)
    }

    func testNegativeSpendIsIgnoredAndZeroSpendIsEmpty() throws {
        try Data(#"{"id":"x","name":"X","today":[{"name":"a","amount":-3},{"name":"b","amount":0}]}"#.utf8).write(to: root.appendingPathComponent("x.json"))
        XCTAssertTrue(feed.agents(in: root)[0].today.isEmpty)
        XCTAssertEqual(ClaudeLog.cost("claude-opus-5-6", ["output_tokens": 0, "input_tokens": 0]), 0)
    }

    func testNegativeTokensDoNotFlipTodayIntoNothingUseful() {
        let log = ClaudeLog(root: root)
        add(line("assistant", tool("Read", id: "r1"), out: -50))
        log.start()
        XCTAssertTrue(log.snapshot().today.allSatisfy { $0.part >= 0 && $0.part <= 1 })
        XCTAssertEqual(log.snapshot().jobs.count, 1)
    }

    func testWorkJustBeforeMidnightIsStillBusyJustAfter() {
        let midnight = Calendar.current.startOfDay(for: Date())
        var now = midnight - 60
        let log = ClaudeLog(root: root) { now }
        add(line("assistant", tool("Bash", id: "b1"), at: now))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        now = midnight + 60
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testYesterdaySpendDoesNotCountAfterMidnight() {
        let midnight = Calendar.current.startOfDay(for: Date())
        var now = midnight - 30
        let log = ClaudeLog(root: root) { now }
        add(line("assistant", tool("Read", id: "r1"), out: 1_000_000, at: now))
        log.start()
        XCTAssertFalse(log.snapshot().today.isEmpty)
        now = midnight + 30
        XCTAssertTrue(log.snapshot().today.isEmpty)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testQuestionAskedBeforeMidnightStillWaitsAfter() {
        let midnight = Calendar.current.startOfDay(for: Date())
        var now = midnight - 120
        let log = ClaudeLog(root: root) { now }
        add(line("assistant", tool("AskUserQuestion", id: "q1"), at: now))
        log.start()
        now = midnight + 120
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testSpendAfterMidnightStartsANewDay() {
        let midnight = Calendar.current.startOfDay(for: Date())
        var now = midnight - 10
        let log = ClaudeLog(root: root) { now }
        add(line("assistant", tool("Read", id: "r1"), out: 1_000_000, at: now))
        log.start()
        now = midnight + 10
        add(line("assistant", tool("Read", id: "r2"), id: "m2", out: 1_000_000, at: now))
        log.read(file)
        XCTAssertEqual(log.snapshot().today.count, 1)
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }

    func testAQuestionInAnOpenSessionStaysAsLongAsItTakes() throws {
        let folder = root.appendingPathComponent("live"), t = Date()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        add(line("assistant", tool("AskUserQuestion", id: "q"), at: t))
        try Data(#"{"pid":\#(getpid()),"sessionId":"s1","startedAt":\#(t.timeIntervalSince1970 * 1000),"status":"idle"}"#.utf8).write(to: folder.appendingPathComponent("\(getpid()).json"))
        var now = t; let log = ClaudeLog(root: root, clock: { now })
        log.meet(folder); log.start(); now = t + 20 * 3600
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking])
    }

    func testYesterdaysSharesAreNotTodays() throws {
        let f = root.appendingPathComponent("codex.json")
        try Data(#"{"id":"codex","name":"Codex","left":40,"today":[{"name":"app","amount":3}]}"#.utf8).write(to: f)
        XCTAssertEqual(feed.agents(in: root).first?.today.count, 1)
        try FileManager.default.setAttributes([.modificationDate: Calendar.current.startOfDay(for: Date()) - 60], ofItemAtPath: f.path)
        XCTAssertEqual(feed.agents(in: root).first?.today.count, 0)
    }

    func testASessionGoesByItsName() throws {
        let folder = root.appendingPathComponent("live"), t = Date(), log = ClaudeLog(root: root)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        add(line("assistant", tool("Bash", id: "b"), at: t)); log.start()
        func called(_ more: String) throws -> String? {
            try Data(#"{"pid":\#(getpid()),"sessionId":"s1","startedAt":\#(t.timeIntervalSince1970 * 1000),"status":"busy"\#(more)}"#.utf8).write(to: folder.appendingPathComponent("\(getpid()).json"))
            log.meet(folder); return log.snapshot().jobs.first?.project
        }
        let plain = try called("")
        XCTAssertEqual(try called(#","name":"Fix the login page""#), "Fix the login page")
        XCTAssertEqual(try called(#","name":"desktop-23","nameSource":"derived""#), plain)
        XCTAssertEqual(Step.short("Fix the login page"), "Fix the login page")
        XCTAssertEqual(Step.short("Rework the whole settings window"), "Rework the whole setting…")
    }

    func testOneQuestionIsOneQuestionWhoeverTellsUs() throws {
        let folder = root.appendingPathComponent("live"), t = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down) - 60), log = ClaudeLog(root: root)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func says(_ status: String, _ at: Date) throws -> [String] {
            try Data(#"{"pid":\#(getpid()),"sessionId":"s1","startedAt":\#(Date().timeIntervalSince1970 * 1000),"status":"\#(status)","statusUpdatedAt":\#(at.timeIntervalSince1970 * 1000)}"#.utf8).write(to: folder.appendingPathComponent("\(getpid()).json"))
            log.meet(folder); return log.snapshot().jobs.filter { $0.state == .asking }.map(\.mark)
        }
        add(line("user", "go", at: t - 5)); log.start()
        let first = try says("waiting", t + 1.2)          // the list knows first
        XCTAssertEqual(first.count, 1)
        add(line("assistant", tool("AskUserQuestion", id: "q"), at: t)); log.read(file)
        XCTAssertEqual(try says("waiting", t + 1.2), first)
        add(line("user", [["type": "tool_result", "tool_use_id": "q"]], at: t + 20)); log.read(file)
        XCTAssertEqual(try says("waiting", t + 1.2), first)          // answered, the list has not caught up: nothing new to say
        XCTAssertEqual(try says("busy", t + 20), [])
        XCTAssertNotEqual(try says("waiting", t + 30), first)
    }
}
