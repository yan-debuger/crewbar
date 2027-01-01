import Darwin
import XCTest
@testable import CrewbarCore

/// Tries to break taking turns: light-command skips, who occupies a place, and how long a let-in still counts.
final class LoadPassTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000), gb: UInt64 = 1 << 30
    func p(_ pid: Int32, _ parent: Int32, born: TimeInterval = -100, _ memory: UInt64 = 0, _ work: TimeInterval = 0) -> Load.Process {
        .init(pid: pid, parent: parent, born: t + born, memory: memory, work: work)
    }
    func load(_ all: [Load.Process], under: Set<Int32> = [10], at: TimeInterval = 0, aside: Set<Int32> = []) -> Load {
        Load(all, under: under, aside: aside, at: t + at)
    }
    func start(_ command: String) -> Start? {
        let obj: [String: Any] = ["hook_event_name": "PreToolUse", "tool_name": "Bash", "session_id": "s", "tool_input": ["command": command]]
        return Start(try! JSONSerialization.data(withJSONObject: obj))
    }

    /// What is shown is one line. What is weighed keeps its line breaks, or a heavy second line would ride on a light first word.
    func testASecondLineThatIsHeavyStillTakesAPlace() {
        let parsed = start("cd Sources\nswift build")
        XCTAssertEqual(parsed?.what, "cd Sources swift build")
        XCTAssertFalse(Start.light("cd Sources\nswift build"), "split still sees two commands when the newline is kept")
        XCTAssertFalse(Start.light(parsed!.command), "weighed as it was written")
        XCTAssertFalse(Start.light(start("ls\npython3 train.py")!.command))
        XCTAssertFalse(Start.light(start("echo hi\nnpm test")!.command))
        XCTAssertFalse(Start.light(start("sleep 1\nswift test")!.command))
        XCTAssertFalse(Start.light(start("set -e\nnpm test")!.command), "first word set is not on the light list, so this one still queues")
    }

    /// Familiar will not allow rg --pre on the card. The queue's light list only looks at the program name.
    func testRipgrepThatRunsAPreprocessorIsNotLight() {
        XCTAssertFalse(Start.light("rg --pre ./unpack.sh pattern"))
        XCTAssertFalse(Start.light("rg --hostname-bin ./host.sh pattern"))
    }

    /// make, compilers and test runners reap children. The tree's CPU total then drops even while the rest is still working.
    func testAChildExitingDoesNotMakeABusyTreeLookIdle() {
        let before = load([p(20, 10, gb, 0.1), p(21, 20, gb, 10)], at: 0)
        let now = load([p(20, 10, gb, 1.1)], at: 1)          // child 21 finished; the root kept using a core
        XCTAssertEqual(now.trees.first?.memory, gb)
        XCTAssertGreaterThan(now.trees.first?.work ?? 0, 1)
        XCTAssertEqual(now.taken(since: before, letIn: []), 1)
    }

    /// Two windows of the same agent are two PIDs. Looking only under the waiter hides the other window's heavy job.
    func testWorkUnderAnotherAgentPidIsInvisibleUnlessThatPidIsAskedFor() {
        let all = [p(20, 10, gb, 5), p(40, 11, gb, 5)]
        let onlyWaiter = load(all, under: [11], at: 1)
        let both = load(all, under: [10, 11], at: 1)
        XCTAssertEqual(onlyWaiter.trees.map(\.root), [40])
        XCTAssertEqual(both.trees.count, 2)
        XCTAssertEqual(onlyWaiter.taken(since: nil, letIn: []), 1, "the job under pid 10 is not in this reading")
        XCTAssertEqual(both.taken(since: nil, letIn: []), 2)
        // So Door asks for every agent that has run a command, for as long as it lives.
    }

    /// After three seconds a let-in that has not shown a process no longer occupies a place.
    func testACommandSlowToStartLeavesAGap() {
        XCTAssertEqual(load([], at: 2.9).taken(since: nil, letIn: [(10, t)]), 1)
        XCTAssertEqual(load([], at: 3.1).taken(since: nil, letIn: [(10, t)]), 0)
        let late = [p(20, 10, born: 3.2, 1000)]
        XCTAssertEqual(load(late, at: 4).taken(since: nil, letIn: [(10, t)]), 1, "once it shows, settling counts it again")
    }

    /// Door reads every waiting helper's agent, then writes "w". The helper gives up at two seconds.
    func testWeighingThisProcessTreeFitsInTheHoldTimeout() {
        let began = Date()
        _ = Load.read(under: [getpid()])
        XCTAssertLessThan(Date().timeIntervalSince(began), 1.5)
    }
}
