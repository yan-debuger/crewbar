import XCTest
@testable import CrewbarCore

/// Tries to break the time-ordered let-in matching, the 3s/10s placeholder, and rg -z on the light list.
final class LoadSignoffTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000), gb: UInt64 = 1 << 30
    func p(_ pid: Int32, _ parent: Int32, born: TimeInterval = -100, _ memory: UInt64 = 0, _ work: TimeInterval = 0) -> Load.Process {
        .init(pid: pid, parent: parent, born: t + born, memory: memory, work: work)
    }
    func load(_ all: [Load.Process], under: Set<Int32> = [10], at: TimeInterval = 0) -> Load {
        Load(all, under: under, at: t + at)
    }

    /// First wait already ran out, then a second command was let in, then the first process finally showed.
    func testALateFirstProcessStillBelongsToTheFirstLetIn() {
        let first = [p(20, 10, born: 4.0, gb, 1)]
        XCTAssertEqual(load([], at: 3.1).taken(since: nil, letIn: [(10, t)]), 0, "the known 3s gap")
        XCTAssertEqual(load(first, at: 4.2).taken(since: nil, letIn: [(10, t), (10, t + 3.2)]), 2, "late first process is not the second let-in showing up")
    }

    /// The second job appears first. Count still has to be two while the first has not shown.
    func testTheFasterSecondJobDoesNotEatTheFirstPlaceholder() {
        let secondOnly = [p(21, 10, born: 0.2, 1000)]
        XCTAssertEqual(load(secondOnly, at: 0.3).taken(since: nil, letIn: [(10, t), (10, t + 0.1)]), 2)
        let both = [p(21, 10, born: 0.2, 1000), p(20, 10, born: 0.4, 1000)]
        XCTAssertEqual(load(both, at: 0.5).taken(since: nil, letIn: [(10, t), (10, t + 0.1)]), 2)
    }

    /// A child that started just before the let-in can be claimed by the 0.5s grace. The count still has to stay honest.
    func testAChildBornJustBeforeTheLetInDoesNotHideASecondJob() {
        let early = [p(20, 10, born: -0.3, 1000)]
        XCTAssertEqual(load(early, at: 0.2).taken(since: nil, letIn: [(10, t)]), 1)
        let earlyAndSecond = [p(20, 10, born: -0.3, 1000), p(21, 10, born: 0.15, 1000)]
        XCTAssertEqual(load(earlyAndSecond, at: 0.3).taken(since: nil, letIn: [(10, t), (10, t + 0.1)]), 2)
    }

    /// Older than the grace: this process is not the one that was just let in.
    func testAChildBornWellBeforeTheLetInIsNotClaimed() {
        let old = [p(20, 10, born: -2, gb, 5)]
        let before = load(old, at: 0)
        let now = load([p(20, 10, born: -2, gb, 5.8)], at: 1)
        XCTAssertEqual(now.taken(since: before, letIn: [(10, t + 1)]), 2, "busy old tree plus the new let-in still waiting to show")
    }

    func testMemoryPressureKeepsThePlaceholderPastThreeSeconds() {
        XCTAssertEqual(load([], at: 3.1).taken(since: nil, letIn: [(10, t)], .none), 0)
        XCTAssertEqual(load([], at: 3.1).taken(since: nil, letIn: [(10, t)], .some), 1)
        XCTAssertEqual(load([], at: 3.1).taken(since: nil, letIn: [(10, t)], .severe), 1)
        XCTAssertEqual(load([], at: 10.1).taken(since: nil, letIn: [(10, t)], .some), 0)
    }

    func testRipgrepZipFlagsStayOffTheLightList() {
        for c in ["rg -z pattern", "rg -nz pattern", "rg --search-zip pattern", "rg --search-zip=true pattern", "cd src && rg -z foo", "rg pattern | rg -z other"] {
            XCTAssertFalse(Start.light(c), c)
        }
        XCTAssertTrue(Start.light("rg pattern"))
        XCTAssertTrue(Start.light("rg --glob '*.zip' pattern"), "a zip glob is not search-zip")
        XCTAssertTrue(Start.light("grep -z pattern"), "grep -z is NUL lines, not a decompressor")
    }

    /// After the placeholder window, a small late process still occupies while it is settling.
    func testALateSmallProcessSettlesEvenAfterThePlaceholderEnded() {
        let late = [p(20, 10, born: 3.2, 1000)]
        XCTAssertEqual(load(late, at: 4).taken(since: nil, letIn: [(10, t)]), 1)
        XCTAssertEqual(load(late, at: 19).taken(since: nil, letIn: [(10, t)]), 0, "small after settling")
    }

    func testThreeLetInsWithOneProcessStillCountThreeWhileWaiting() {
        let one = [p(20, 10, born: 0.2, 1000)]
        XCTAssertEqual(load(one, at: 0.4).taken(since: nil, letIn: [(10, t), (10, t + 0.1), (10, t + 0.2)]), 3)
    }

    func testAnotherAgentsProcessIsNotClaimedByThisLetIn() {
        let other = Load([p(40, 11, born: 0.1, gb, 1)], under: [10, 11], at: t + 0.2)
        XCTAssertEqual(other.taken(since: nil, letIn: [(10, t)]), 2, "agent 11's tree is busy on its own, agent 10 is still coming")
    }

    /// A command that already showed and ended still holds the place until the placeholder window ends.
    func testAFinishedJobStillHoldsUntilThePlaceholderEnds() {
        XCTAssertEqual(load([], at: 1.0).taken(since: nil, letIn: [(10, t)]), 1)
        XCTAssertEqual(load([], at: 2.9).taken(since: nil, letIn: [(10, t)]), 1)
    }

    func testAProcessBornMoreThanHalfASecondEarlyIsNotClaimed() {
        let early = [p(20, 10, born: -0.6, 1000)]
        XCTAssertEqual(load(early, at: 0.2).taken(since: nil, letIn: [(10, t)]), 1, "unmatched small tree, let-in still coming")
        XCTAssertEqual(load(early, at: 3.1).taken(since: nil, letIn: [(10, t)]), 0, "grace missed and placeholder ended: small tree is invisible")
    }

    func testNewlineRipgrepZipIsNotLight() {
        XCTAssertFalse(Start.light("ls\nrg -z pattern"))
        XCTAssertFalse(Start.light("ls\nrg --search-zip pattern"))
        XCTAssertTrue(Start.light("rg -n pattern"))
    }
}
