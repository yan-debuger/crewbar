import XCTest
@testable import CrewbarCore

final class CoreTests: XCTestCase {
    var root: URL!, feed = Feed()
    override func setUp() { root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try! FileManager.default.createDirectory(at: root.appendingPathComponent("-w-app"), withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    var file: String { ClaudeLog.real(root).appendingPathComponent("-w-app/s1.jsonl").path }
    func line(_ kind: String, _ content: Any, id: String = "m1", stop: String? = nil, out: Int = 1_000_000, at: Date = Date()) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var m: [String: Any] = ["content": content, "id": id, "model": "claude-opus-5-6"]
        if kind == "assistant" { m["usage"] = ["output_tokens": out] }
        if let stop { m["stop_reason"] = stop }
        return String(decoding: try! JSONSerialization.data(withJSONObject: ["type": kind, "timestamp": f.string(from: at), "cwd": "/w/app/sub", "message": m]), as: UTF8.self) + "\n"
    }
    func add(_ s: String) {
        if !FileManager.default.fileExists(atPath: file) { FileManager.default.createFile(atPath: file, contents: nil) }
        let h = FileHandle(forWritingAtPath: file)!; h.seekToEndOfFile(); h.write(Data(s.utf8)); try! h.close()
    }
    func tool(_ name: String, _ input: [String: Any] = [:]) -> [[String: Any]] { [["type": "tool_use", "name": name, "input": input]] }

    func testStatesAndCountingOnce() {
        let log = ClaudeLog(root: root)
        add(line("assistant", tool("Edit", ["file_path": "/x/a.py"])) + line("assistant", tool("Edit", ["file_path": "/x/a.py"])))
        add(line("assistant", tool("Read"), id: "m2", out: 3_000_000))
        log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.project), ["app"])
        XCTAssertEqual(log.snapshot().today, [Share("app", 1)])
        add(line("assistant", tool("AskUserQuestion"), id: "m3")); log.read(file)
        XCTAssertEqual(log.snapshot().jobs.first?.state, .asking)
        add(line("assistant", [["type": "text", "text": "ok"]], id: "m4", stop: "end_turn")); log.read(file)
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }
    func testNewRoundStartsItsOwnClock() {
        let log = ClaudeLog(root: root), start = Calendar.current.startOfDay(for: Date()), now = max(Date(), start + 2)
        add(line("assistant", [["type": "text", "text": "ok"]], stop: "end_turn", at: start + 1)); add(line("assistant", tool("Read"), id: "m2", at: now))
        log.start(); XCTAssertEqual(log.snapshot().jobs.first!.since.timeIntervalSince(now), 0, accuracy: 0.01)
    }
    func testHalfLineWaits() {
        let log = ClaudeLog(root: root), whole = line("assistant", tool("Read"))
        add(String(whole.prefix(50))); log.start(); XCTAssertTrue(log.snapshot().jobs.isEmpty)
        add(String(whole.dropFirst(50))); log.read(file); XCTAssertEqual(log.snapshot().jobs.count, 1)
    }
    func testNewDayStartsFromZero() {
        var now = Date(); let log = ClaudeLog(root: root) { now }
        add(line("assistant", tool("Read"))); log.start(); XCTAssertFalse(log.snapshot().today.isEmpty)
        now += 86400; XCTAssertTrue(log.snapshot().today.isEmpty); XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }
    func testYesterdayIsSkippedInLongFiles() {
        let old = line("user", String(repeating: "x", count: 900_000), at: Date() - 86400 * 2)
        add(String(repeating: old, count: 12) + line("assistant", tool("Read")))
        let log = ClaudeLog(root: root); log.start(); XCTAssertEqual(log.snapshot().today.count, 1)
    }
    func testProjectNames() {
        XCTAssertEqual(ClaudeLog.project(cwd: "/Users/a/My App-20261225-cc/src", folder: "-Users-a-My-App-20261225-cc"), "My App")
        XCTAssertEqual(ClaudeLog.project(cwd: "/Users/a/星图/app", folder: "-Users-a---"), "星图")
    }
    func testCommandsKeepOnlyTheProgram() {
        XCTAssertEqual(Step.command("cd /secret && TOKEN=abc /usr/bin/python3 run.py --key 1"), "python3")
        XCTAssertFalse(Step.command("'weird thing' x").contains("weird"))
        XCTAssertFalse(Step.command("echo 'a;Secret123 | b'").contains("Secret"))
    }
    func testNonsenseDates() throws {
        XCTAssertNil(ClaudeLog.time("9999999999-1-1T1:1:1"))
        try Data(#"{"id":"x","name":"X","resets":1e30,"jobs":[{"project":"p","since":1e30}]}"#.utf8).write(to: root.appendingPathComponent("x.json"))
        XCTAssertNil(feed.agents(in: root)[0].resets); XCTAssertLessThan(feed.agents(in: root)[0].jobs[0].since, Date() + 5)
    }
    func testRewrittenFileIsReadAgain() {
        let log = ClaudeLog(root: root); add(line("assistant", tool("Read")) + line("assistant", tool("Read"), id: "m2")); log.start()
        try! FileManager.default.removeItem(atPath: file); add(line("assistant", tool("AskUserQuestion"), id: "m9")); log.read(file)
        XCTAssertEqual(log.snapshot().jobs.first?.state, .asking)
    }
    func testFirstWordsAfterMidnightCount() {
        var now = Calendar.current.startOfDay(for: Date()) + 86399; let log = ClaudeLog(root: root) { now }
        add(line("assistant", tool("Read"), at: now)); log.start(); now += 5
        add(line("assistant", tool("Read"), id: "m2", at: now)); log.read(file)
        XCTAssertEqual(log.snapshot().today.count, 1)
    }
    func testJobsKeepTheirClockAndPipesAreIgnored() throws {
        try Data(#"{"id":"x","name":"X","jobs":[{"project":"p"}]}"#.utf8).write(to: root.appendingPathComponent("x.json")); mkfifo(root.appendingPathComponent("z.json").path, 0o600)
        let first = feed.agents(in: root)[0].jobs[0].since; usleep(20_000)
        XCTAssertEqual(feed.agents(in: root).map { $0.jobs[0].since }, [first])
    }
    func testQuestionFromLastNightStillWaits() {
        let night = Calendar.current.startOfDay(for: Date()) - 600
        add(line("assistant", tool("Read"), at: night - 5)); add(line("assistant", tool("AskUserQuestion"), id: "m2", at: night)); try! FileManager.default.setAttributes([.modificationDate: night], ofItemAtPath: file)
        let log = ClaudeLog(root: root) { night + 3600 }; log.start()
        XCTAssertEqual(log.snapshot().jobs.first?.state, .asking); XCTAssertTrue(log.snapshot().today.isEmpty)
    }
    func testFailureIsNeverQuietAndOneIdIsOneAgent() throws {
        for f in ["a", "b"] { try Data(#"{"id":"x","name":"\#(f)","jobs":[{"project":"p","state":"failed"}]}"#.utf8).write(to: root.appendingPathComponent(f + ".json")) }
        let all = feed.agents(in: root), (mood, n) = Agent.mood(all)
        XCTAssertEqual(all.map(\.name), ["a"]); XCTAssertEqual(mood, .failed); XCTAssertEqual(n, 1); XCTAssertEqual(Agent.mood([]).0, .quiet)
    }
    func testMovingTimeZoneKeepsToday() {
        let midnight = Calendar.current.startOfDay(for: Date()); var now = midnight - 60
        add(line("assistant", tool("Read"), at: midnight + 5))
        let log = ClaudeLog(root: root) { now }; log.start(); now = midnight + 60
        XCTAssertFalse(log.snapshot().today.isEmpty)
    }
    func testTwinJobsAreTwoRows() throws {
        try Data(#"{"id":"x","name":"X","jobs":[{"id":"1","project":"p"},{"id":"1","project":"q"}]}"#.utf8).write(to: root.appendingPathComponent("x.json"))
        XCTAssertEqual(Set(feed.agents(in: root)[0].jobs.map(\.id)).count, 2)
    }
    func testLongToolRunStaysButASilentSessionGoes() {
        let t = Calendar.current.startOfDay(for: Date()) + 60; var now = t + 3600
        add(line("assistant", tool("Bash"), at: t))
        let log = ClaudeLog(root: root) { now }; log.start()
        XCTAssertEqual(log.snapshot().jobs.count, 1); now = t + 3 * 3600; XCTAssertEqual(log.snapshot().jobs.count, 0)
    }
    func testInterruptedInsideTheResult() {
        add(line("assistant", tool("Bash"))); add(line("user", [["type": "tool_result", "content": "[Request interrupted by user for tool use]"]]))
        let log = ClaudeLog(root: root); log.start(); XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }
    func testInterruptedToolIsNotBusy() {
        add(line("assistant", tool("Bash"))); add(line("user", [["type": "tool_result", "content": "x"], ["type": "text", "text": "[Request interrupted by user for tool use]"]]))
        let log = ClaudeLog(root: root); log.start(); XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }
    func testRealPathOfAFolderNotThereYet() {
        XCTAssertEqual(ClaudeLog.real(URL(fileURLWithPath: "/var/tmp/none/deep")).path, "/private/var/tmp/none/deep")
    }
    func testCutShortIsDoneAndUnknownStatesAreNotJobs() throws {
        add(line("assistant", [["type": "text", "text": "x"]], stop: "max_tokens"))
        let log = ClaudeLog(root: root); log.start(); XCTAssertTrue(log.snapshot().jobs.isEmpty)
        try Data(#"{"id":"x","name":"X","jobs":[{"project":"p","state":"done"},{"project":"q"}]}"#.utf8).write(to: root.appendingPathComponent("x.json"))
        XCTAssertEqual(feed.agents(in: root)[0].jobs.map(\.project), ["q"])
    }
    func testSpeakingBeforeAToolIsStillWork() {
        add(line("assistant", [["type": "text", "text": "x"]], stop: "tool_use"))
        let log = ClaudeLog(root: root); log.start(); XCTAssertEqual(log.snapshot().jobs.count, 1)
    }
    func testToolsSideBySideAllCount() {
        let t = Calendar.current.startOfDay(for: Date()) + 60
        add(line("assistant", [["type": "tool_use", "id": "a", "name": "Bash", "input": [:]], ["type": "tool_use", "id": "b", "name": "Bash", "input": [:]]], at: t)); add(line("user", [["type": "tool_result", "tool_use_id": "a"]], at: t))
        let log = ClaudeLog(root: root) { t + 3600 }; log.start(); XCTAssertEqual(log.snapshot().jobs.count, 1)
    }
    func testReadingFromBeforeTheResetIsOld() {
        var a = Agent(id: "a", name: "A"); a.left = 0.1; a.read = Date() - 600; a.resets = Date() - 60; XCTAssertTrue(a.isStale())
        a.resets = Date() + 60; XCTAssertFalse(a.isStale())
    }
    func testCommandsForClaudeCodeAreNotWork() {
        add(line("assistant", [["type": "text", "text": "x"]], stop: "end_turn")); add(line("user", [["type": "text", "text": "<command-name>/exit</command-name>"]]))
        let log = ClaudeLog(root: root); log.start(); XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }
    func testQuestionStandsWhileOtherToolsRun() {
        func use(_ id: String, _ name: String) -> [[String: Any]] { [["type": "tool_use", "id": id, "name": name, "input": [String: Any]()]] }
        func back(_ id: String) -> [[String: Any]] { [["type": "tool_result", "tool_use_id": id, "content": "x"]] }
        let log = ClaudeLog(root: root), t = Date() - 30
        add(line("assistant", use("q", "AskUserQuestion"), at: t)); add(line("assistant", use("r", "Read"), at: t + 1)); add(line("user", back("r"), at: t + 5)); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.asking]); XCTAssertEqual(log.snapshot().jobs[0].since.timeIntervalSince(t), 0, accuracy: 0.01)   // same notification, not a second one
        add(line("user", back("q"), at: t + 9)); log.read(file); XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
        add(line("assistant", use("p", "ExitPlanMode"), at: t + 10)); add(line("user", "never mind", at: t + 11)); log.read(file); XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])
    }
    func testTerminalSessionsAreAway() {
        for (from, away) in [("cli", true), ("claude-desktop", false)] {
            try? FileManager.default.removeItem(atPath: file)
            add("{\"entrypoint\":\"\(from)\"," + line("assistant", tool("AskUserQuestion")).dropFirst())
            let log = ClaudeLog(root: root); log.start()
            XCTAssertEqual(log.snapshot().jobs.map(\.away), [away], from)
        }
    }
    func testHelpersGoOnAfterTheMainSessionStops() throws {
        let log = ClaudeLog(root: root), side = ClaudeLog.real(root).appendingPathComponent("-w-app/s1/subagents/h.jsonl"), t = Date() - 300
        try FileManager.default.createDirectory(at: side.deletingLastPathComponent(), withIntermediateDirectories: true)
        add(line("assistant", tool("Agent"), at: t)); add(line("assistant", [["type": "text", "text": "ok"]], id: "m2", stop: "end_turn", at: t + 1))
        var text = line("assistant", tool("Bash"), id: "h1", at: t + 2); try Data(text.utf8).write(to: side); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.step), [Step.left(1)])          // quiet for five minutes, but its command may still run
        text += line("assistant", tool("SubagentHandback"), id: "h2", at: t + 3) + line("user", [["type": "tool_result", "content": "x"]], at: t + 4)
        try Data(text.utf8).write(to: side); log.start(); log.read(side.path)
        XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }
    func testPrices() {
        let u = ["input_tokens": 1e6, "cache_read_input_tokens": 1e6, "output_tokens": 1e6]
        for (m, want) in [("claude-opus-5-6", 24.2), ("claude-opus-4-8", 30.5), ("claude-fable-5-2", 48.2), ("claude-sonnet-5-6", 12.1), ("claude-sonnet-5", 12.2), ("claude-haiku-5-5", 3.05), ("claude-haiku-4-5", 6.1)] { XCTAssertEqual(ClaudeLog.cost(m, u), want, accuracy: 0.001, m) }
    }
    func testJobsOfASilentFeedAreOver() throws {
        let f = root.appendingPathComponent("a.json"); try Data(#"{"id":"a","name":"A","jobs":[{"project":"x"}]}"#.utf8).write(to: f)
        XCTAssertEqual(feed.agents(in: root)[0].jobs.count, 1)
        try FileManager.default.setAttributes([.modificationDate: Date() - 7 * 3600], ofItemAtPath: f.path)
        XCTAssertTrue(feed.agents(in: root)[0].blind)
    }
    func testCompactSummaryIsNotWork() {
        add(line("assistant", [["type": "text", "text": "ok"]], stop: "end_turn")); add("{\"isCompactSummary\":true," + line("user", "This session is being continued").dropFirst())
        let log = ClaudeLog(root: root); log.start(); XCTAssertTrue(log.snapshot().jobs.isEmpty)
    }
    func testCommandLeavesAFailureAsItWas() {
        let t = Date() - 60, fail = "{\"isApiErrorMessage\":true," + line("assistant", [["type": "text", "text": "x"]], at: t).dropFirst()
        add(fail + line("user", "<command-name>/model</command-name>", at: t + 30)); let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.map(\.state), [.failed]); XCTAssertEqual(log.snapshot().jobs[0].since.timeIntervalSince(t), 0, accuracy: 0.01)
    }
    func testClaudeCodeSaysWhoIsRunningAndWaiting() throws {
        var note = root.appendingPathComponent("live/1.json")
        let folder = root.appendingPathComponent("live"), log = ClaudeLog(root: root), t = Date() - 60, me = Double(Date().timeIntervalSince1970 * 1000)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func says(_ status: String, _ at: Date = Date(), started: Double? = nil, pid: Int32 = getpid(), what: String? = nil) throws {
            var d: [String: Any] = ["pid": pid, "sessionId": "s1", "startedAt": started ?? me, "status": status, "statusUpdatedAt": at.timeIntervalSince1970 * 1000]; d["waitingFor"] = what
            try JSONSerialization.data(withJSONObject: d).write(to: note)
        }
        func jobs() -> [Job] { log.meet(folder); return log.snapshot().jobs }
        add(line("assistant", tool("Bash"), at: t)); log.start(); log.meet(root.appendingPathComponent("none")); XCTAssertEqual(log.snapshot().jobs.map(\.state), [.working])          // an older Claude Code: go by the log
        note = folder.appendingPathComponent("\(getpid()).json")
        try says("busy"); XCTAssertEqual(jobs().map(\.host), [getpid()]); try Data("{\"pid\":".utf8).write(to: note); XCTAssertEqual(jobs().map(\.host), [getpid()])          // caught half written
        try says("waiting", what: "permission prompt"); XCTAssertEqual(jobs().map(\.state), [.asking]); XCTAssertEqual(jobs()[0].step, say("Waiting for your OK", "等待批准"))
        try says("busy"); XCTAssertEqual(jobs().map(\.state), [.working])
        try says("idle", t - 5); XCTAssertEqual(jobs().count, 1); try says("idle"); XCTAssertEqual(jobs(), [])          // stopped without a word in the log
        try says("busy", started: 1000); XCTAssertEqual(jobs(), []); try says("busy", pid: 99_999_999); XCTAssertEqual(jobs(), [])          // crashed, and its number may be someone else's now
        try FileManager.default.removeItem(at: note); note = folder.appendingPathComponent("x.json"); try Data("{}".utf8).write(to: note); XCTAssertEqual(jobs().count, 1)          // a format we do not know
        try FileManager.default.removeItem(at: note); XCTAssertEqual(jobs(), [])
    }
    func testLongBuildStaysWhileClaudeCodeIsBusy() throws {
        let folder = root.appendingPathComponent("live"), log = ClaudeLog(root: root); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        add(line("assistant", tool("Bash"), at: Date() - 4 * 3600)); log.start(); XCTAssertEqual(log.snapshot().jobs, [])
        try JSONSerialization.data(withJSONObject: ["pid": getpid(), "sessionId": "s1", "startedAt": Date().timeIntervalSince1970 * 1000, "status": "busy"]).write(to: folder.appendingPathComponent("1.json"))
        log.meet(folder); XCTAssertEqual(log.snapshot().jobs.count, 1)
    }
    func testAskingAgainIsNews() {
        let t = Date(); XCTAssertNotEqual(Job(id: "a", project: "", step: "", state: .asking, since: t).mark, Job(id: "a", project: "", step: "", since: t).mark)
    }
    func testUndatedReadingTakesTheFilesDate() throws {
        let f = root.appendingPathComponent("a.json"); try Data(#"{"id":"a","name":"A","left":50}"#.utf8).write(to: f)
        XCTAssertFalse(feed.agents(in: root)[0].isStale())
        try FileManager.default.setAttributes([.modificationDate: Date() - 7 * 3600], ofItemAtPath: f.path)
        XCTAssertTrue(feed.agents(in: root)[0].isStale())
    }
    func testFeedIdsCannotLeaveTheFolder() throws {
        for (i, id) in ["..", "../x", "a b", ".x", ""].enumerated() { try Data("{\"id\":\"\(id)\",\"name\":\"X\"}".utf8).write(to: root.appendingPathComponent("\(i).json")) }
        XCTAssertTrue(feed.agents(in: root).isEmpty)
    }
    func testWidgetForgetsJobsWithoutTheApp() {
        var a = Agent(id: "a", name: "A"); a.left = 0.5; a.jobs = [Job(id: "1", project: "p", step: "s", since: Date())]
        XCTAssertEqual(Snapshot([a]).crew(at: Date())[0].jobs.count, 1)
        XCTAssertTrue(Snapshot([a]).crew(at: Date() + 3600)[0].jobs.isEmpty)
        let gone = Snapshot([a], at: nil).crew(at: Date())[0]; XCTAssertTrue(gone.jobs.isEmpty && gone.blind); XCTAssertEqual(gone.line, say("Crewbar isn’t open", "Crewbar 未打开")); XCTAssertEqual(gone.left, 0.5)
    }
    func testFeeds() throws {
        try Data(#"{"id":"x","name":"X","left":140,"jobs":[{"project":"p","state":"asking"}],"today":[{"name":"a","amount":3},{"name":"b","amount":1}]}"#.utf8).write(to: root.appendingPathComponent("x.json"))
        try Data("{broken".utf8).write(to: root.appendingPathComponent("y.json"))
        let a = feed.agents(in: root)
        XCTAssertFalse(a[0].blind)
        try Data(#"{"id":"h","name":"H"}"#.utf8).write(to: root.appendingPathComponent(".h.json")); XCTAssertEqual(feed.agents(in: root).count, 1)
        try Data(#"{"id":"z","name":"Z"}"#.utf8).write(to: root.appendingPathComponent("y.json")); XCTAssertEqual(feed.agents(in: root).last?.blind, true)
        XCTAssertEqual(a.count, 1); XCTAssertEqual(a[0].left, 1); XCTAssertEqual(a[0].asking, 1); XCTAssertEqual(a[0].today, [Share("a", 0.75), Share("b", 0.25)])
    }
}
