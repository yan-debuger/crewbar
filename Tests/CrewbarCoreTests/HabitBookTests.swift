import XCTest
@testable import CrewbarCore

final class HabitBookTests: XCTestCase {
    var dir = "", home = ""
    override func setUp() {
        dir = NSTemporaryDirectory() + "crewbar-book-" + UUID().uuidString; try! FileManager.default.createDirectory(atPath: dir + "/project", withIntermediateDirectories: true)
        dir = Reach.real(dir)!; home = dir + "/kept"
    }
    override func tearDown() { try? FileManager.default.removeItem(atPath: dir) }
    func ask(_ command: String, agent: String = "claude") -> Ask {
        Ask(agent: agent, try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": dir + "/project", "tool_name": "Bash", "tool_input": ["command": command]]))!
    }
    /// What happens to one question after the other when every card is answered with yes: true where a card comes up.
    func cards(_ book: HabitBook, _ command: String, _ times: Int) -> [Bool] {
        (0..<times).map { _ in let a = ask(command); guard book.meets(a) != nil else { return false }; _ = book.answered(a, true); return true }
    }
    func mode(_ path: String) -> Int { (try? FileManager.default.attributesOfItem(atPath: path))?[.posixPermissions] as? Int ?? -1 }

    func testAskedLessAndLessAndEveryYesIsWrittenDown() {
        let book = HabitBook(folder: home)
        let t = true, f = false
        XCTAssertEqual(cards(book, "npm test", 18), [t, t, t, f, t, f, t, f, f, f, t, f, f, f, t, f, f, f])          // every time, every second, every fourth, and then no more
        XCTAssertEqual(book.entries.count, 11); XCTAssertEqual(book.entries.first?.what, "npm test"); XCTAssertEqual(book.entries.first?.sort, "npm test")
        XCTAssertEqual(book.kept.map(\.habit.every), [0]); XCTAssertEqual(book.kept.first?.habit.passed, 11)
        XCTAssertEqual(mode(home + "/habits.json"), 0o600); XCTAssertEqual(mode(home + "/allowed.tsv"), 0o600); XCTAssertEqual(mode(home), 0o700)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: home).sorted(), ["allowed.tsv", "habits.json"])          // nothing half written is left lying
    }
    func testKeptFromOneRunToTheNext() {
        _ = cards(HabitBook(folder: home), "npm test", 15)
        let again = HabitBook(folder: home)
        XCTAssertNil(again.meets(ask("npm test"))); XCTAssertEqual(again.entries.count, 9)
        XCTAssertEqual(again.meets(ask("npm run build")), 0)          // another kind starts from nothing
    }
    func testOneNoAndItIsAskedEveryTimeAgain() {
        let book = HabitBook(folder: home)
        _ = cards(book, "npm test", 3)
        XCTAssertNil(book.meets(ask("npm test")))
        let a = ask("npm test"); XCTAssertEqual(book.meets(a), 0); XCTAssertEqual(book.answered(a, false), 1)
        XCTAssertEqual(cards(book, "npm test", 3), [true, true, true]); XCTAssertEqual(book.entries.count, 1)          // what went through before stays written down
    }
    func testForgottenIsAskedEveryTime() {
        let book = HabitBook(folder: home)
        _ = cards(book, "npm test", 15); book.forget(book.kept[0].key)
        XCTAssertTrue(book.kept.isEmpty); XCTAssertEqual(cards(book, "npm test", 2), [true, true])
    }
    func testWhatIsHeldOrComesFromAScriptIsNeverCounted() {
        let book = HabitBook(folder: home)
        for c in ["rm -rf build", "python3 x.py", "cat /etc/hosts", "cat ~/.ssh/id_rsa"] { XCTAssertEqual(cards(book, c, 12), Array(repeating: true, count: 12), c) }
        for _ in 0..<12 { let a = ask("npm test", agent: "script"); XCTAssertEqual(book.meets(a), 0); XCTAssertNil(book.answered(a, true)) }
        XCTAssertTrue(book.kept.isEmpty); XCTAssertTrue(book.entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: home + "/allowed.tsv"))
    }
    func testPushingIsNeverLeftUnaskedForGood() {
        let book = HabitBook(folder: home)
        let all = cards(book, "git push origin main", 40)
        XCTAssertEqual(Array(all.suffix(8)), [false, false, true, false, false, false, true, false]); XCTAssertEqual(book.kept.map(\.habit.every), [4])          // three go through, the fourth waits for you, for as long as it goes on
    }
    func testAfterAMonthItIsAskedOnceMore() {
        let book = HabitBook(folder: home), start = Date()
        _ = cards(book, "npm test", 15)
        XCTAssertNil(book.meets(ask("npm test"), now: start + 29 * 86400))
        let a = ask("npm test"); XCTAssertEqual(book.meets(a, now: start + 31 * 86400), 9)          // and says how many went through
        XCTAssertNil(book.answered(a, true, now: start + 31 * 86400)); XCTAssertNil(book.meets(ask("npm test"), now: start + 32 * 86400))
    }
    func testTheRecordStaysSmall() {
        let book = HabitBook(folder: home)
        _ = cards(book, "npm test", 15)
        for _ in 0..<1500 { XCTAssertNil(book.meets(ask("npm test"))) }
        let size = (try? FileManager.default.attributesOfItem(atPath: home + "/allowed.tsv"))?[.size] as? Int ?? 0
        XCTAssertLessThanOrEqual(size, HabitBook.room); XCTAssertGreaterThanOrEqual(book.entries.count, HabitBook.lines); XCTAssertLessThan(book.entries.count, 1500)
        XCTAssertEqual(HabitBook(folder: home).entries.count, book.entries.count)
        XCTAssertEqual(book.kept.first?.habit.passed, 1508)          // the count goes on, whatever the record has let go of
    }
    /// Your own answers stand there too, whatever they were about, in plain words and without the keys in them.
    func testYourOwnAnswersAreWrittenDown() {
        let book = HabitBook(folder: home)
        book.told(ask("rm -rf build"), false); book.told(ask("git push origin main", agent: "codex"), true); book.told(ask("curl -H 'Authorization: Bearer abc.def' https://a.example\n\techo x"), true); XCTAssertNotNil(book.meets(ask("npm test")))
        for b in [book, HabitBook(folder: home)] {
            let e = b.entries; XCTAssertEqual(e.map(\.by), [.yes, .yes, .no]); XCTAssertEqual(e.map(\.unasked), [false, false, false])
            XCTAssertEqual(e[2].gist, say("permanently delete “build”", "永久删除“build”")); XCTAssertEqual(e[1].gist, say("push code", "推送代码")); XCTAssertEqual(e[1].agent, "codex"); XCTAssertFalse(e[0].what.contains("abc.def")); XCTAssertEqual(e[0].gist, say("run a command", "运行命令"))
        }
        XCTAssertTrue(book.kept.isEmpty); XCTAssertFalse(try! String(contentsOfFile: home + "/allowed.tsv", encoding: .utf8).contains("abc.def"))
    }
    /// Lines from before this was known stay readable.
    func testOlderLinesAreStillRead() {
        try! FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        try! "1766900000\t~/p\tnpm test\tnpm test\n1766900100\t~/p\tgit push\tgit push\tt\nnonsense\n".write(toFile: home + "/allowed.tsv", atomically: true, encoding: .utf8)
        let e = HabitBook(folder: home).entries
        XCTAssertEqual(e.map(\.what), ["git push", "npm test"]); XCTAssertEqual(e.map(\.by), [.timed, .habit]); XCTAssertEqual(e.map(\.gist), ["", ""])
    }
    func testWithNoFolderNothingIsWritten() {
        var h = Habit(); h.yes = 7; h.asked = Date()
        let a = ask("npm test"), book = HabitBook(folder: nil, habits: [a.habit!: h])
        XCTAssertNil(book.meets(a)); XCTAssertTrue(book.entries.isEmpty)
    }
}
