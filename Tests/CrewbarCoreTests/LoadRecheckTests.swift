import XCTest
@testable import CrewbarCore

/// Recheck after the newline, per-process CPU, and rg --pre fixes.
final class LoadRecheckTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000), gb: UInt64 = 1 << 30
    func p(_ pid: Int32, _ parent: Int32, born: TimeInterval = -100, _ memory: UInt64 = 0, _ work: TimeInterval = 0) -> Load.Process {
        .init(pid: pid, parent: parent, born: t + born, memory: memory, work: work)
    }
    func load(_ all: [Load.Process], under: Set<Int32> = [10], at: TimeInterval = 0) -> Load {
        Load(all, under: under, at: t + at)
    }
    func start(_ command: String) -> Start? {
        let obj: [String: Any] = ["hook_event_name": "PreToolUse", "tool_name": "Bash", "session_id": "s", "tool_input": ["command": command]]
        return Start(try! JSONSerialization.data(withJSONObject: obj))
    }

    func testTheHookKeepsTheNewlineThatLightNowReads() {
        let parsed = start("cd Sources\nswift build")
        XCTAssertEqual(parsed?.command, "cd Sources\nswift build")
        XCTAssertEqual(parsed?.what, "cd Sources swift build")
        XCTAssertTrue(Start.light(parsed!.what), "the flattened line looks like one light cd")
        XCTAssertFalse(Start.light(parsed!.command))
        XCTAssertFalse(Start.light(start("ls\nrg --pre ./unpack.sh pattern")!.command))
    }

    func testRipgrepEqualsFormAndSearchZip() {
        XCTAssertFalse(Start.light("rg --pre=./unpack.sh pattern"))
        XCTAssertFalse(Start.light("rg --hostname-bin=./host.sh pattern"))
        XCTAssertFalse(Start.light("rg -z pattern"), "search-zip still starts another program")
        XCTAssertFalse(Start.light("rg --search-zip pattern"))
        XCTAssertFalse(Start.light("rg --pretty pattern"), "--pre prefix also catches --pretty; conservative, not a hole")
        XCTAssertTrue(Start.light("rg pattern"))
    }

    func testIdleTreeWithTheSameProcessesDoesNotTakeAPlace() {
        let before = load([p(20, 10, gb, 10)], at: 0)
        let now = load([p(20, 10, gb, 10.01)], at: 1)
        XCTAssertEqual(now.taken(since: before, letIn: []), 0)
    }

    func testANewChildKeepsAQuietParentBusy() {
        let before = load([p(20, 10, gb, 10)], at: 0)
        let now = load([p(20, 10, gb, 10.01), p(21, 20, 0, 0)], at: 1)
        XCTAssertEqual(now.taken(since: before, letIn: []), 1, "the process list changed, so it still counts as busy")
    }

    func testParentWorkIsStillSeenWhenAChildLeaves() {
        let before = load([p(20, 10, gb, 0.2), p(21, 20, 0, 8)], at: 0)
        let now = load([p(20, 10, gb, 1.0)], at: 1)
        XCTAssertEqual(now.trees.first?.work ?? 0, 1.0, accuracy: 0.001)
        XCTAssertEqual(now.taken(since: before, letIn: []), 1)
    }

    func testWorkIsComparedPerProcessNotByTheTreeTotal() {
        // Total work stays 10.2, but pid 20 itself did 0.8s of work. A sum would look almost idle.
        let before = load([p(20, 10, gb, 1.0), p(21, 20, 0, 9.0)], at: 0)
        let now = load([p(20, 10, gb, 1.8), p(21, 20, 0, 8.4)], at: 1)
        XCTAssertEqual(now.trees.first?.work ?? 0, 10.2, accuracy: 0.001)
        XCTAssertEqual(now.taken(since: before, letIn: []), 1)
    }

    func testASlowStartStillFreesThePlaceAtThreeSeconds() {
        XCTAssertEqual(load([], at: 3.1).taken(since: nil, letIn: [(10, t)]), 0)
        XCTAssertEqual(load([], at: 3.3).taken(since: nil, letIn: [(10, t), (10, t + 3.2)]), 1, "the first let-in is forgotten, only the second still counts")
    }

    func testShortOfMemoryThePlaceIsKeptLonger() {
        XCTAssertEqual(load([], at: 9).taken(since: nil, letIn: [(10, t)], .some), 1)
        XCTAssertEqual(load([], at: 11).taken(since: nil, letIn: [(10, t)], .some), 0, "over before anyone looked")
    }

    /// The first job shows up after the three-second window. Its process is then also counted as the second let-in showing up.
    func testALateProcessHidesTheJobLetInDuringTheGap() {
        let first = [p(20, 10, born: 4.0, gb, 1)]
        XCTAssertEqual(load(first, at: 4.2).taken(since: nil, letIn: [(10, t), (10, t + 3.2)]), 2, "first job is visible, second was let in and has not shown yet")
    }
}
