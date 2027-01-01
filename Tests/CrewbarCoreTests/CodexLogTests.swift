import SQLite3
import XCTest
@testable import CrewbarCore

final class CodexLogTests: XCTestCase {
    private var home: URL!, now = Date()
    private var memory: URL { home.appendingPathComponent("book.json") }
    private let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
    override func setUp() { home = FileManager.default.temporaryDirectory.appendingPathComponent("codex \(UUID().uuidString)"); try! FileManager.default.createDirectory(at: home, withIntermediateDirectories: true); now = noon }
    override func tearDown() { try? FileManager.default.removeItem(at: home) }
    private func sql(_ s: String, _ n: Int = 5) {
        var db: OpaquePointer?; XCTAssertEqual(sqlite3_open(home.appendingPathComponent("state_\(n).sqlite").path, &db), SQLITE_OK); defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, s, nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(db)))
    }
    private func table(_ n: Int = 5) { sql("CREATE TABLE threads (id TEXT, name TEXT, title TEXT, cwd TEXT, rollout_path TEXT, source TEXT, tokens_used INTEGER, created_at INTEGER, updated_at INTEGER, archived INTEGER)", n) }
    private func add(_ id: String, _ name: String? = nil, _ cwd: String = "/w/Tide", source: String = "vscode", tokens: Int = 0, made: TimeInterval = -60, moved: TimeInterval = -10, file: String = "/nowhere", put: Int = 0) {
        sql("INSERT INTO threads VALUES ('\(id)', \(name.map { "'\($0)'" } ?? "NULL"), 'my first message', '\(cwd)', '\(file)', '\(source)', \(tokens), \(Int((now + made).timeIntervalSince1970)), \(Int((now + moved).timeIntervalSince1970)), \(put))")
    }
    private func log() -> CodexLog { CodexLog(home: home, memory: memory, clock: { self.now }) }
    private func names(_ l: CodexLog) -> [String: Double]? { l.snapshot().map { Dictionary(uniqueKeysWithValues: $0.today.map { ($0.name, ($0.part * 100).rounded()) }) } }

    func testWhoIsBusy() {
        table(); add("a", "Fix the tide table"); add("b", nil, "/w/Reef", source: "cli", moved: -90); add("c", "Done long ago", moved: -130)
        add("d", source: #"{"subagent":{"other":"guardian"}}"#); add("e", "Put away", put: 1)
        let jobs = log().snapshot()!.jobs
        XCTAssertEqual(Set(jobs.map(\.project)), ["Fix the tide table", "Reef"])
        XCTAssertEqual(jobs.first { $0.project == "Reef" }?.away, true); XCTAssertEqual(jobs.first { $0.project != "Reef" }?.away, false)
        XCTAssertFalse(jobs.contains { ($0.project + $0.step).contains("my first message") })          // what was typed stays where it was typed
    }
    func testAFileThatStillGrowsIsBusyAndTheClockStands() {
        table(); let f = home.appendingPathComponent("r.jsonl"); try! Data("x".utf8).write(to: f)
        try! FileManager.default.setAttributes([.modificationDate: now - 5], ofItemAtPath: f.path); add("a", moved: -600, file: f.path)
        let l = log(), first = l.snapshot()!.jobs; XCTAssertEqual(first.count, 1)
        now += 60; try! FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: f.path)
        XCTAssertEqual(l.snapshot()!.jobs.map(\.mark), first.map(\.mark))
        now += 121; XCTAssertEqual(l.snapshot()!.jobs, [])
    }
    func testTodayIsOnlyWhatCameToday() {
        table(); add("new", nil, "/w/Tide", tokens: 300, made: -3600); add("old", nil, "/w/Reef", tokens: 9_000_000, made: -5 * 86400)
        let l = log(); XCTAssertEqual(names(l), ["Tide": 100])                    // the old one was never seen before, so it starts from here
        sql("UPDATE threads SET tokens_used = 9000100 WHERE id = 'old'"); XCTAssertEqual(names(l), ["Tide": 75, "Reef": 25])
        XCTAssertEqual(names(log()), ["Tide": 75, "Reef": 25])                     // and survives a restart
        now += 86400; XCTAssertEqual(names(l), [:])                                // midnight
        sql("UPDATE threads SET tokens_used = 350 WHERE id = 'new'"); XCTAssertEqual(names(l), ["Tide": 100])
    }
    func testChatsHaveNoProject() {
        table(); add("a", nil, NSHomeDirectory() + "/Documents/Codex/2027-01-01/x", tokens: 5); XCTAssertEqual(names(log())?.count, 1); XCTAssertEqual(log().snapshot()!.today[0].name, say("Chats", "对话"))
    }
    func testTheNewestTableCounts() {
        table(5); add("a"); table(12); XCTAssertEqual(log().snapshot()!.jobs, []); XCTAssertEqual(CodexLog.newest(home)?.lastPathComponent, "state_12.sqlite")
    }
    func testWhatWeDoNotKnowSaysNothing() {
        XCTAssertNil(log().snapshot()); sql("CREATE TABLE threads (id TEXT)"); XCTAssertNil(log().snapshot())
        try! Data("not a database, far from it".utf8).write(to: home.appendingPathComponent("state_9.sqlite")); XCTAssertNil(log().snapshot())
    }
    func testItLeavesNothingBehind() {
        table(); add("a"); _ = log().snapshot(); let dir = Set(try! FileManager.default.contentsOfDirectory(atPath: home.path))
        XCTAssertEqual(dir, ["state_5.sqlite", "book.json"])
        sql("PRAGMA journal_mode=WAL"); let before = try! Data(contentsOf: home.appendingPathComponent("state_5.sqlite")); _ = log().snapshot()
        XCTAssertEqual(Set(try! FileManager.default.contentsOfDirectory(atPath: home.path)), dir); XCTAssertEqual(try! Data(contentsOf: home.appendingPathComponent("state_5.sqlite")), before)
    }
    func testReadsWhileCodexWrites() {
        table(); sql("PRAGMA journal_mode=WAL"); var db: OpaquePointer?; sqlite3_open(home.appendingPathComponent("state_5.sqlite").path, &db); defer { sqlite3_close(db) }
        let t = Int(now.timeIntervalSince1970); XCTAssertEqual(sqlite3_exec(db, "INSERT INTO threads VALUES ('a', 'Live', '', '/w/Tide', '', 'vscode', 7, \(t), \(t), 0)", nil, nil, nil), SQLITE_OK)          // still in the -wal
        XCTAssertEqual(log().snapshot()!.jobs.map(\.project), ["Live"])
    }
}
