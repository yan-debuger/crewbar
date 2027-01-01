import XCTest
@testable import CrewbarCore

/// When a limit will run out at the pace so far.
final class PaceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func five(_ left: Double, used hours: Double) -> Limit { Limit("5-hour", left, resets: now + (5 - hours) * 3600, lasts: 5 * 3600) }
    func testRunsOutBeforeTheReset() {
        XCTAssertEqual(five(0.4, used: 2).gone(read: now, at: now)!.timeIntervalSince(now), 0.4 / 0.6 * 2 * 3600, accuracy: 1)
    }
    func testSaysNothingWhenItLasts() {
        XCTAssertNil(five(0.7, used: 2).gone(read: now, at: now))
        XCTAssertNil(five(0.6, used: 2).gone(read: now, at: now), "exactly on pace")
        XCTAssertNil(five(0.61, used: 2).gone(read: now, at: now))
    }
    func testNeedsEnoughToGoBy() {
        XCTAssertNil(five(0.8, used: 0.3).gone(read: now, at: now), "too early")
        XCTAssertNil(five(0.95, used: 0.6).gone(read: now, at: now), "hardly touched")
        XCTAssertNil(five(0, used: 2).gone(read: now, at: now), "gone already")
        XCTAssertNil(Limit("Monthly", 0.1, resets: now + 86400).gone(read: now, at: now), "nobody said how long it lasts")
        XCTAssertNil(Limit("5-hour", 0.1, resets: nil, lasts: 18000).gone(read: now, at: now))
        XCTAssertNil(five(0.4, used: 2).gone(read: nil, at: now))
        XCTAssertNil(Limit("5-hour", 0.1, resets: now + 9 * 3600, lasts: 18000).gone(read: now, at: now), "a reset further off than it lasts")
    }
    func testOldReadingsForetellNothing() {
        XCTAssertNil(Limit("Weekly", 0.3, resets: now + 4 * 86400, lasts: 7 * 86400).gone(read: now - 7 * 3600, at: now))
        XCTAssertNil(five(0.05, used: 3).gone(read: now - 1800, at: now), "it should be gone by now, so the number is old")
    }
    func testWordsOnlyWhenItRunsOut() {
        var a = Agent(id: "claude", name: "Claude Code"); a.read = now; a.left = 0.4
        a.limits = [five(0.4, used: 2)]; a.resets = a.limits[0].resets
        XCTAssertNotNil(a.runsOut(a.limits[0], at: now))
        XCTAssertTrue(Glance.of(a, now: now).detail.contains(a.runsOut(a.limits[0], at: now)!))
        XCTAssertTrue(Glance.of(a, now: now).detail.contains(when(a.resets!, at: now)), "the reset is still there")
        a.limits = [five(0.8, used: 2)]; a.left = 0.8
        XCTAssertEqual(Glance.of(a, now: now).detail, say("Resets \(when(a.resets!, at: now))", "\(when(a.resets!, at: now)) 重置"))
    }
    private func said(_ left: Double, used hours: Double, at t: Date, of all: Double = 5) -> [String] {
        var a = Agent(id: "claude", name: "Claude Code"); a.read = t
        return a.fate(Limit("x", left, resets: t + (all - hours) * 3600, lasts: all * 3600), resets: t + (all - hours) * 3600, at: t)
    }
    func testPastMidnightItStillSaysTheHour() {
        let late = Calendar.current.startOfDay(for: now) + 23 * 3600
        let end = said(0.4, used: 2, at: late).last!          // an hour and twenty minutes on
        XCTAssertTrue(end.contains("20"), end)
    }
    func testDaysAheadItSaysOnlyTheDay() {
        let ways = said(0.6, used: 48, at: now, of: 168)
        XCTAssertFalse(ways.last!.contains(":"), ways.last!); XCTAssertFalse(ways.last!.contains(" 用完"), ways.last!)
    }
    func testToFiveMinutesAndNeverTheNextFew() {
        let noon = Calendar.current.startOfDay(for: now) + 12 * 3600
        let end = said(0.31, used: 2, at: noon).last!          // 12:53:54
        XCTAssertTrue(end.contains("12:55"), end)
        XCTAssertNil(five(0.02, used: 2).gone(read: now, at: now), "two and a half minutes")
    }
    func testRoundedDownIsStillFiveMinutesOff() {
        let t = Calendar.current.startOfDay(for: now) + 12 * 3600 + 140          // 12:02:20, and out at 12:07:25
        let left = 305.0 / (305 + 7200)
        XCTAssertEqual(said(left, used: 2, at: t).count, 1)
    }
    func testAlmostAWeekAheadItSaysTheDate() {
        XCTAssertTrue(said(0.8, used: 72, at: now, of: 24 * 30).last!.contains(say("Jan", "月")))
    }
    func testNeverAsLateAsTheReset() {
        let t = Calendar.current.startOfDay(for: now) + 12 * 3600
        for m in stride(from: 6.0, to: 60, by: 1) { for left in stride(from: 0.05, to: 0.9, by: 0.05) {          // a short one, where five minutes are a lot
            let ways = said(left, used: 1 - m / 60, at: t, of: 1); if ways.count == 2 { XCTAssertNotEqual(ways[1].filter(\.isNumber), when(t + m * 60, at: t).filter(\.isNumber)) }
        } }
    }
    func testLowAndIdleSaysItToo() {
        var a = Agent(id: "claude", name: "Claude Code"); a.read = now; a.left = 0.15; a.limits = [five(0.15, used: 2)]; a.resets = a.limits[0].resets
        XCTAssertEqual(Glance.idle([a], now: now).details, a.fate(a.limits[0], resets: a.resets, at: now)); XCTAssertEqual(Glance.idle([a], now: now).details.count, 2)
    }
    func testProgramsSayHowLongALimitLasts() {
        let codex = Data(#"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":60,"windowDurationMins":300,"resetsAt":1800010800},"secondary":{"usedPercent":10,"windowDurationMins":10080,"resetsAt":1800400000}}}}"#.utf8)
        XCTAssertEqual(Reading.codex(codex, at: now)?.limits.map(\.lasts), [18000, 604800])
    }
}
