import XCTest
@testable import CrewbarCore

/// Allowed often enough without a no, the same kind is asked every second time, every fourth, and then no more.
final class HabitTests: XCTestCase {
    func testAskedLessAndLess() {
        var h = Habit(), said: [Int?] = [], asked: [Bool] = []
        for _ in 0..<3 { XCTAssertTrue(h.asks()); said.append(h.answered(true)) }
        XCTAssertEqual(said, [nil, nil, 2]); XCTAssertEqual(h.every, 2)
        for _ in 0..<4 { let a = h.asks(); asked.append(a); if a { said.append(h.answered(true)) } }
        XCTAssertEqual(asked, [false, true, false, true]); XCTAssertEqual(said.suffix(2), [nil, 4]); XCTAssertEqual(h.every, 4)
        asked = []; for _ in 0..<8 { let a = h.asks(); asked.append(a); if a { said.append(h.answered(true)) } }
        XCTAssertEqual(asked, [false, false, false, true, false, false, false, true]); XCTAssertEqual(said.last, 0); XCTAssertEqual(h.every, 0)
        for _ in 0..<50 { XCTAssertFalse(h.asks()) }
        XCTAssertEqual(h.passed, 2 + 6 + 50)
    }
    func testWhatLeavesTheMacIsNeverLeftUnasked() {
        XCTAssertTrue(Habit.sends("git push")); XCTAssertTrue(Habit.sends("git add, git commit, git push")); XCTAssertFalse(Habit.sends("npm test")); XCTAssertFalse(Habit.sends("read"))
        var h = Habit()
        for _ in 0..<20 { _ = h.answered(true, out: true) }
        XCTAssertEqual(h.every, 4)
        XCTAssertEqual((0..<8).map { _ in h.asks() }, [false, false, false, true, true, true, true, true])          // three go through, and then it waits for you
        XCTAssertEqual(try JSONDecoder().decode(Habit.self, from: JSONEncoder().encode(h)), h)
        XCTAssertEqual(try JSONDecoder().decode(Habit.self, from: Data(#"{"yes":7,"since":0,"passed":2}"#.utf8)).every, 0)          // written before this was told apart
    }
    func testOneNoAndItIsAskedEveryTimeAgain() {
        var h = Habit(); for _ in 0..<7 { _ = h.answered(true) }
        XCTAssertEqual(h.every, 0); XCTAssertEqual(h.answered(false), 1); XCTAssertEqual(h, Habit()); XCTAssertTrue(h.asks())
        var fresh = Habit(); XCTAssertNil(fresh.answered(false))          // nothing changed, nothing to say
    }
    func testNotAnsweredIsAskedAgain() {
        var h = Habit(); for _ in 0..<3 { _ = h.answered(true) }
        XCTAssertFalse(h.asks()); XCTAssertTrue(h.asks()); XCTAssertTrue(h.asks()); XCTAssertTrue(h.asks())          // put off, or answered in the app itself: no yes was given here
        let was = h; var new = Habit(); XCTAssertTrue(new.asks()); XCTAssertEqual(new, Habit()); XCTAssertEqual(h, was)          // asking changes nothing
    }
    func testOnceInAWhileItIsStillYourDecision() {
        let start = Date(timeIntervalSince1970: 1_800_000_000); var h = Habit()
        for _ in 0..<7 { _ = h.answered(true, now: start) }
        XCTAssertFalse(h.asks(now: start + 29 * 86400)); XCTAssertTrue(h.asks(now: start + 31 * 86400)); XCTAssertTrue(h.asks(now: start + 32 * 86400))
        XCTAssertNil(h.answered(true, now: start + 32 * 86400)); XCTAssertFalse(h.asks(now: start + 33 * 86400)); XCTAssertEqual(h.passed, 2)
    }
    func testKeptAsItWas() throws {
        var h = Habit(); for _ in 0..<5 { _ = h.answered(true, now: Date(timeIntervalSince1970: 1_800_000_000)) }; _ = h.asks()
        XCTAssertEqual(try JSONDecoder().decode(Habit.self, from: JSONEncoder().encode(h)), h)
    }
    func testKindsInEverydayWords() {
        XCTAssertEqual(Habit.name("npm test, pytest"), Habit.name("npm test")); XCTAssertEqual(Habit.name("git add, git commit").components(separatedBy: say(", ", "、")).count, 2)
        XCTAssertTrue(Habit.name("page a.b").hasSuffix("a.b")); XCTAssertTrue(Habit.name("zig").hasSuffix("zig")); XCTAssertNotEqual(Habit.name("git push"), "git push")
        XCTAssertEqual(Set([0, 1, 2, 4].map(Habit.next)).count, 4)
    }
}
