import XCTest
@testable import CrewbarCore

final class LoadTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000), gb: UInt64 = 1 << 30
    func p(_ pid: Int32, _ parent: Int32, born: TimeInterval = -100, _ memory: UInt64 = 0, _ work: TimeInterval = 0) -> Load.Process { .init(pid: pid, parent: parent, born: t + born, memory: memory, work: work) }
    func load(_ all: [Load.Process], at: TimeInterval = 0, aside: Set<Int32> = []) -> Load { Load(all, under: [10], aside: aside, at: t + at) }

    func testAddsUpWhatACommandStarted() {
        let l = load([p(10, 1, 9 * gb), p(20, 10), p(21, 20, gb / 2, 3), p(22, 21, gb / 2, 4), p(30, 1, 5 * gb)])
        XCTAssertEqual(l.trees.count, 1); XCTAssertEqual(l.trees.first?.memory, gb); XCTAssertEqual(l.trees.first?.work, 7)
    }
    func testBigAndBusyTakesAPlaceBigAndIdleDoesNot() {
        let before = load([p(20, 10, gb, 10), p(21, 10, gb, 10)], at: -1), now = load([p(20, 10, gb, 10.9), p(21, 10, gb, 10.01)])
        XCTAssertEqual(now.taken(since: before, letIn: []), 1); XCTAssertEqual(now.taken(since: nil, letIn: []), 2, "not known yet: careful")
    }
    func testWhatWasLetInCountsUntilItShows() {
        XCTAssertEqual(load([], at: 1).taken(since: nil, letIn: [(10, t)]), 1)
        XCTAssertEqual(load([], at: 4).taken(since: nil, letIn: [(10, t)]), 0, "over before anyone looked, or still being asked about")
        let young = [p(20, 10, born: 0.2, 1000)]
        XCTAssertEqual(load(young, at: 5).taken(since: nil, letIn: [(10, t)]), 1); XCTAssertEqual(load(young, at: 20).taken(since: nil, letIn: [(10, t)]), 0, "small after all")
    }
    func testNothingIsCountedTwice() { XCTAssertEqual(load([p(20, 10, born: 0.2, gb)], at: 2).taken(since: nil, letIn: [(10, t)]), 1) }
    func testTwoLetInTogetherAreTwoEvenWhenOneIsSlowerToShow() {
        XCTAssertEqual(load([p(20, 10, born: 0.05)], at: 0.1).taken(since: nil, letIn: [(10, t), (10, t + 0.01)]), 2)
        XCTAssertEqual(load([p(20, 10, born: 0.05), p(21, 10, born: 0.06)], at: 0.2).taken(since: nil, letIn: [(10, t), (10, t + 0.01)]), 2)
    }
    func testThoseInLineAreNoWork() { XCTAssertTrue(load([p(20, 10, born: 0), p(21, 20, born: 0)], aside: [21]).trees.isEmpty) }
    func testALoopOfParentsEnds() { XCTAssertEqual(load([p(20, 10), p(21, 22), p(22, 21)]).trees.count, 1) }

    func testRoomFollowsTheMacAndItsMemory() {
        XCTAssertEqual([8, 16, 24, 36, 48, 128].map { Queue.room(.none, memory: $0 * gb) }, [1, 1, 2, 3, 4, 4])
        XCTAssertEqual(Queue.room(.some, memory: 128 * gb), 1); XCTAssertEqual(Queue.room(.severe, memory: 128 * gb), 0)
    }
    func testFirstComeFirstServed() {
        var q = Queue(); for w in ["a", "b"] { q.join(.init(agent: "claude", session: "", what: w, since: t)) }
        XCTAssertNil(q.next(taken: 2, room: 2, at: t)); XCTAssertEqual(q.next(taken: 1, room: 2, at: t)?.what, "a"); XCTAssertEqual(q.next(taken: 0, room: 1, at: t)?.what, "b"); XCTAssertNil(q.next(taken: 0, room: 1, at: t))
    }
    func testNobodyWaitsForEverAndTheyDoNotGoAllAtOnce() {
        var q = Queue(); for w in ["a", "b"] { q.join(.init(agent: "claude", session: "", what: w, since: t)) }
        let late = t + Queue.patience
        XCTAssertNil(q.next(taken: 0, room: 0, at: late - 1)); XCTAssertEqual(q.next(taken: 0, room: 0, at: late)?.what, "a"); XCTAssertNil(q.next(taken: 0, room: 0, at: late + 1)); XCTAssertEqual(q.next(taken: 0, room: 0, at: late + 5)?.what, "b")
    }
    func testLeaving() { var q = Queue(); let p = Queue.Place(agent: "claude", session: "", what: "a"); q.join(p); XCTAssertTrue(q.leave(p.id)); XCTAssertFalse(q.leave(p.id)) }

    func testLightOnes() {
        for c in ["ls -la", "git status", "cat a | grep b", "cd src && rg foo", "git diff HEAD~1"] { XCTAssertTrue(Start.light(c), c) }
        for c in ["swift build", "npm test", "./x.sh", "python3 a.py", "ls && make", "bash -c 'ls'", "cat $(make)", "git gc", "", "find . -exec make"] { XCTAssertFalse(Start.light(c), c) }
    }
    func testReadsTheHook() {
        XCTAssertEqual(Start(Data(#"{"hook_event_name":"PreToolUse","tool_name":"Bash","session_id":"s","tool_input":{"command":"make\nall"}}"#.utf8))?.what, "make all")
        XCTAssertNil(Start(Data(#"{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"make"}}"#.utf8))); XCTAssertNil(Start(Data("x".utf8)))
    }
    func testWeighsARealProcess() throws {
        let p = Foundation.Process(); p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = ["5"]; try p.run(); defer { p.terminate() }
        let l = Load.read(under: [getpid()]); let mine = l.trees.first { $0.root == p.processIdentifier }
        XCTAssertNotNil(mine); XCTAssertGreaterThan(mine?.memory ?? 0, 0); XCTAssertLessThan(abs(mine?.born.timeIntervalSinceNow ?? 99), 5)
    }
}
