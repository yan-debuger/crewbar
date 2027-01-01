import XCTest
@testable import CrewbarCore

/// The ring panel: one crew in open-time order, leftover credits soonest first, and the two lines at the bottom.
final class PanelListTests: XCTestCase {
    func agent(_ id: String, open: Bool?, jobs: [Job] = [], left: Double? = nil, read: Date? = nil) -> Agent {
        var a = Agent(id: id, name: id); a.open = open; a.jobs = jobs; a.left = left; a.read = read; return a
    }
    func job(_ state: Job.State) -> Job { Job(id: "1", project: "P", step: "S", state: state, since: Date()) }

    func testClosedAndIdleSitApart() {
        XCTAssertTrue(agent("kiro", open: false).shut)
        XCTAssertFalse(agent("claude", open: true).shut)
        XCTAssertFalse(agent("gemini", open: nil).shut)          // cannot tell: stays with the rest
    }
    func testAJobKeepsAClosedAppOnTop() {
        XCTAssertFalse(agent("codex", open: false, jobs: [job(.working)]).shut)
        XCTAssertFalse(agent("claude", open: false, jobs: [job(.asking)]).shut)
        XCTAssertFalse(agent("cursor", open: false, jobs: [job(.failed)]).shut)
    }
    func testCreditsAreNotAnAppRow() {
        var c = Agent(id: "loose", name: "Credits"); c.credits = [Credit("Gift", "$5")]
        XCTAssertTrue(c.loose); XCTAssertFalse(c.shut)
    }
    func testAStaleZeroStillHasANumber() {
        let now = Date(); var a = agent("workbuddy", open: false, left: 0, read: now - 7 * 3600)
        XCTAssertTrue(a.shut); XCTAssertTrue(a.isStale(at: now)); XCTAssertEqual(a.left, 0)
        a.left = 0.52; a.read = now - 5 * 86400
        XCTAssertTrue(a.isStale(at: now)); XCTAssertEqual(a.left, 0.52)
    }
    func testNeverReadHasNoNumber() {
        XCTAssertNil(agent("kiro", open: false).left)
        XCTAssertEqual(Glance.of(agent("kiro", open: false)).title, "kiro")
        XCTAssertTrue(Glance.of(agent("kiro", open: false)).detail.contains(say("Doesn’t share its allowance", "未提供额度查询")))
        XCTAssertTrue(Glance.of(agent("codex", open: false)).detail.contains(say("No allowance to read", "暂时读不到额度")))
    }
    func testOpenOrderKeepsClosedAppsInTheSameGrid() {
        let waiting = agent("codex", open: false, jobs: [job(.asking)])
        let closed = agent("kiro", open: false, left: 0.4)
        let open = agent("claude", open: true, left: 0.7)
        let unknown = agent("gemini", open: nil, left: 1)
        let all = Agent.inOrder([closed, open, unknown, waiting])
        XCTAssertEqual(all.filter { !$0.loose }.map(\.id), ["codex", "kiro", "claude", "gemini"])
    }
    func testPurseSoonestFirstAndNoDateLast() {
        let now = Date()
        var a = Agent(id: "a", name: "A"); a.credits = [Credit("Late", "$1", ends: now + 9000), Credit("Open", "2.4M tok")]
        var b = Agent(id: "b", name: "B"); b.credits = [Credit("Soon", "$118", ends: now + 60), Credit("Pts", "320 pts", ends: now + 300)]
        XCTAssertEqual(Agent.purse([a, b]).map(\.name), ["Soon", "Pts", "Late", "Open"])
        XCTAssertEqual(Agent.purse([a, b]).map(\.left), ["$118", "320 pts", "$1", "2.4M tok"])
    }
    func testMuteOnlyWithoutAnyWayToKnow() {
        let now = Date()
        XCTAssertTrue(agent("doubao", open: true).isMute(at: now)); XCTAssertTrue(agent("qwen", open: false).isMute(at: now))
        XCTAssertFalse(agent("qwen", open: false, left: 0.6, read: now).isMute(at: now), "a feed gave it a number")
        XCTAssertTrue(agent("qwen", open: false, left: 0.6, read: now - 90000).isMute(at: now), "but a day later it means nothing")
        XCTAssertFalse(agent("doubao", open: true, jobs: [job(.working)]).isMute(at: now), "at work")
        XCTAssertFalse(agent("cursor", open: false).isMute(at: now), "it can be asked, only not right now")
        var c = Agent(id: "loose", name: "C"); c.credits = [Credit("Gift", "$1")]; XCTAssertFalse(c.isMute(at: now))
    }
    func testIdlePrefersWaitingThenSoonCreditThenLowThenRunning() {
        let now = Calendar.current.startOfDay(for: Date()) + 12 * 3600          // noon, so an hour from now is still today
        var wait = agent("claude", open: true, jobs: [job(.asking)], left: 0.72)
        wait.name = "Claude Code"
        var low = agent("antigravity", open: true, left: 0.17, read: now)
        low.name = "Antigravity"
        let run = agent("codex", open: true, jobs: [job(.working), Job(id: "2", project: "Q", step: "S", since: now)], left: 0.41)
        var loose = Agent(id: "loose", name: "Credits")
        loose.credits = [Credit(say("OpenAI trial", "OpenAI 试用金"), "$118", ends: now + 3600)]
        XCTAssertEqual(Glance.idle([wait, low, run, loose], now: now).title, say("Claude Code is waiting for you", "Claude Code 在等你回复"))
        XCTAssertEqual(Glance.idle([low, run, loose], now: now).title, say("OpenAI trial expires today", "OpenAI 试用金 今天到期"))
        XCTAssertEqual(Glance.idle([low, run], now: now).title, say("Antigravity has 17% left", "Antigravity 只剩 17%"))
        XCTAssertEqual(Glance.idle([run], now: now).title, say("2 running", "2 项正在运行"))
        XCTAssertEqual(Glance.idle([agent("gemini", open: true, left: 1, read: now)], now: now).title, say("Plenty left", "额度充足"))
    }
    func testNobodyAtWorkIsCalledNotOpen() {
        let now = Date(), off = say("Not open", "未打开")
        var a = agent("antigravity", open: false, left: 0.79, read: now - 90)
        XCTAssertTrue(Glance.spoken(a, now: now).contains(off))
        for state in [Job.State.working, .asking] {
            a.jobs = [Job(id: "1", project: "Tide Tables", step: "Editing Tide.swift", state: state, since: now - 60)]
            XCTAssertFalse(Glance.spoken(a, now: now).contains(off)); XCTAssertFalse(Glance.of(a, now: now).detail.contains(off))
        }
        a.jobs[0].state = .failed; XCTAssertTrue(Glance.spoken(a, now: now).contains(off))          // that one has stopped
        a.jobs = []; XCTAssertFalse(Glance.spoken(a, queued: 2, now: now).contains(off))
    }
    func testStaleLowDoesNotRaiseTheIdleLine() {
        let now = Date()
        var stale = agent("cursor", open: true, left: 0.1, read: now - 7 * 3600)
        stale.name = "Cursor"
        XCTAssertTrue(stale.isStale(at: now))
        XCTAssertEqual(Glance.idle([stale], now: now).title, say("No recent allowance", "暂无最新额度"))
    }
    func testHoverNamesTheAgentAndTheCredit() {
        let now = Date()
        var a = agent("qwen", open: false, left: 0.64, read: now - 90)
        a.name = say("Qwen", "千问办公"); a.resets = now + 3600
        let hover = Glance.of(a, now: now)
        XCTAssertTrue(hover.title.contains(a.name)); XCTAssertTrue(hover.title.contains("64"))
        XCTAssertTrue(hover.detail.contains(say("Not open", "未打开")))
        let c = Credit(say("OpenAI trial", "OpenAI 试用金"), "$118", ends: now + 3600)
        XCTAssertTrue(Glance.soon(c, at: now))
        XCTAssertEqual(Glance.of(c, now: now).title, "\(c.name) · $118")
        XCTAssertFalse(Glance.soon(Credit("Later", "$1", ends: now + 10 * 86400), at: now))
    }
    /// Eight rings, seven credits, the join hint and the menu, as they lie on the page.
    func testArrowKeysGoWhereTheyPoint() {
        let rows = Rows.cut(Array(0..<6), by: 4) + Rows.cut(Array(10..<17), by: 3) + [[20], [21]]
        XCTAssertEqual(rows, [[0, 1, 2, 3], [4, 5], [10, 11, 12], [13, 14, 15], [16], [20], [21]])
        XCTAssertEqual(Rows.step(from: 0, in: rows, dx: 1), 1); XCTAssertEqual(Rows.step(from: 5, in: rows, dx: -1), 4)
        XCTAssertNil(Rows.step(from: 3, in: rows, dx: 1), "the end of a row is the end"); XCTAssertNil(Rows.step(from: 4, in: rows, dx: -1)); XCTAssertNil(Rows.step(from: 20, in: rows, dx: 1))
        XCTAssertEqual(Rows.step(from: 1, in: rows, dy: 1), 5); XCTAssertEqual(Rows.step(from: 3, in: rows, dy: 1), 5, "a short row gives its last cell")
        XCTAssertEqual(Rows.step(from: 5, in: rows, dy: 1), 11); XCTAssertEqual(Rows.step(from: 12, in: rows, dy: -1), 5)
        XCTAssertEqual(Rows.step(from: 14, in: rows, dy: 1), 16); XCTAssertEqual(Rows.step(from: 16, in: rows, dy: 1), 20)
        XCTAssertNil(Rows.step(from: 2, in: rows, dy: -1)); XCTAssertNil(Rows.step(from: 21, in: rows, dy: 1))
        XCTAssertEqual(Rows.step(from: 21, in: [[1, 2], [21]], dy: -1, column: .max), 2, "the menu sits on the right")
        XCTAssertNil(Rows.step(from: 99, in: rows, dy: 1)); XCTAssertNil(Rows.step(from: 1, in: [[Int]](), dx: 1)); XCTAssertNil(Rows.step(from: 0, in: rows)); XCTAssertNil(Rows.step(from: 1, in: [[1], []], dy: 1), "an empty row is no way on")
        XCTAssertEqual(Rows.cut([Int](), by: 4), [])
    }
    /// A question on top is a row like any other: No and Yes side by side.
    func testArrowKeysAroundAQuestion() {
        let rows = [["no", "yes"], ["a", "b", "c", "d"], ["more"]]
        XCTAssertEqual(Rows.step(from: "no", in: rows, dx: 1), "yes"); XCTAssertEqual(Rows.step(from: "yes", in: rows, dx: -1), "no")
        XCTAssertEqual(Rows.step(from: "yes", in: rows, dy: 1), "b"); XCTAssertEqual(Rows.step(from: "d", in: rows, dy: -1), "yes"); XCTAssertEqual(Rows.step(from: "a", in: rows, dy: -1), "no")
        XCTAssertNil(Rows.step(from: "no", in: rows, dx: -1))
    }

    func testADayHasAShorterWayToSayIt() {
        let c = Calendar.current, now = c.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9))!
        func ends(_ n: Int) -> [String] { Glance.days(Credit("x", "1", ends: c.date(byAdding: .day, value: n, to: now)), at: now) }
        XCTAssertEqual(ends(0).count, 2); XCTAssertEqual(ends(1).count, 3); XCTAssertEqual(ends(6).count, 2)
        XCTAssertEqual(ends(1).first, say("Tomorrow", "明天")); XCTAssertEqual(ends(6).first, say("Wed", "周三"), "inside the week every cell shows a weekday"); XCTAssertEqual(ends(8).first, say("Jan 1", "1/1"))
        func first(_ n: Int) -> [String] { Glance.days(Credit("x", "1", ends: c.date(byAdding: .day, value: n, to: now)), at: now, first: true) }
        XCTAssertEqual(first(0), [say("Due today", "最早今天")] + ends(0)); XCTAssertEqual(first(3), [say("Due ", "最早") + ends(3)[0]] + ends(3)); XCTAssertEqual(first(8), (chinese ? ["最早1/1"] : ["Due Jan 1", "Due 1/1"]) + ends(8), "with no room for the word, the day alone"); XCTAssertEqual(Glance.days(Credit("x", "1"), at: now, first: true), [""])
        XCTAssertEqual(ends(7), (chinese ? [] : ["Dec 31"]) + ["12/31", ""], "a week on, its weekday would read as today's"); XCTAssertEqual(ends(400).count, 2, "with a year there is no shorter way"); XCTAssertEqual(Glance.days(Credit("x", "1", ends: nil), at: now), [""])
        XCTAssertEqual(ends(3).last, "")
    }

    func testNobodyWithANumberIsNotPlenty() {
        let now = Date(), none = say("No recent allowance", "暂无最新额度")
        XCTAssertEqual(Glance.idle([agent("kiro", open: true)], now: now).title, none)
        var over = agent("codex", open: true, left: 0.9, read: now - 600); over.resets = now - 60
        XCTAssertEqual(Glance.idle([over], now: now).title, none, "a number from before the reset is no number")
        XCTAssertEqual(Glance.idle([over, agent("claude", open: true, left: 0.7, read: now)], now: now).title, say("Plenty left", "额度充足"))
        XCTAssertEqual(Glance.idle([], now: now).title, say("Nothing to show yet", "暂无内容"))
    }
    func testTheLowestIsTheOneNamed() {
        let now = Date()
        XCTAssertEqual(Glance.idle([agent("a", open: true, left: 0.18, read: now), agent("b", open: true, left: 0.05, read: now)], now: now).title, say("b has 5% left", "b 只剩 5%"))
    }
    func testAGiftKeepsItsNameWhenTheOneBeforeItLapses() {
        let now = Date()
        var a = Agent(id: "a", name: "A"), b = Agent(id: "b", name: "B")
        a.credits = [Credit("Gift", "$1", ends: now + 60), Credit("Points", "9", ends: now + 90)]; b.credits = [Credit("Gift", "$2", ends: now + 120)]
        let all = Agent.purse([a, b]); XCTAssertEqual(Set(all.map(\.id)).count, 3, "two feeds may both have a Gift")
        a.credits.removeFirst()
        XCTAssertEqual(Agent.purse([a, b]).map(\.id), Array(all.map(\.id).dropFirst()))
    }
    func testTheSecondLineGetsShorterFromTheEnd() {
        let now = Date()
        var a = agent("codex", open: true, jobs: [job(.asking), Job(id: "2", project: "Q", step: "Editing a very long file name.swift", since: now)], left: 0.41, read: now)
        a.resets = now + 3600
        let d = Glance.of(a, now: now).details
        XCTAssertTrue(d[0].contains("very long")); XCTAssertFalse(d[1].contains("very long"))
        XCTAssertEqual(d.last, say("Waiting for you", "等待回复"), "what needs you goes last")
        XCTAssertTrue(zip(d, d.dropFirst()).allSatisfy { $0.count >= $1.count })
    }
    /// SwiftUI stops the whole app when two choices share a name.
    func testNoLineIsOfferedTwice() {
        let now = Date()
        for jobs in [[], [job(.working)], [job(.asking), job(.failed), job(.working)], [Job(id: "1", project: "P", step: "", since: now)]] {
            for open in [true, false, nil] { for left in [nil, 0.5] {
                var a = agent("x", open: open, jobs: jobs, left: left, read: now); a.resets = now + 3600; a.blind = jobs.isEmpty
                for queued in 0...2 { let d = Glance.of(a, queued: queued, now: now).details; XCTAssertEqual(Set(d).count, d.count, "\(d)") }
            } }
        }
        for n in 0..<400 { for first in [false, true] { let d = Glance.days(Credit("x", "1", ends: now + Double(n) * 86400), at: now, first: first); XCTAssertEqual(Set(d).count, d.count, "\(d)") } }
    }
    func testVoiceOverHearsNoDotsAndNoDash() {
        let now = Date(); var a = agent("cursor", open: false, left: 0.88, read: now - 7 * 3600); a.name = "Cursor"
        XCTAssertEqual(Glance.spoken(a, now: now), say("Cursor, about 88% left, Updated 7h ago, Not open", "Cursor，剩余 约 88%，7 小时前更新，未打开"))
        a.read = now - 5 * 86400; XCTAssertEqual(Glance.spoken(a, now: now), say("Cursor, Last updated 5 days ago, Not open", "Cursor，额度上次更新于 5 天前，未打开"))
        XCTAssertFalse(Glance.spoken(agent("kiro", open: true), now: now).contains("–"))
        XCTAssertEqual(Glance.spoken(Credit("Gift", "$5"), now: now), say("Gift, $5, Doesn’t expire", "Gift，$5，没有到期日"))
    }
    func testAReadingAFewSecondsOldIsJustNow() {
        let now = Date()
        XCTAssertEqual(back(now - 12, now), say("just now", "刚刚")); XCTAssertEqual(back(now + 5, now), say("just now", "刚刚"))
        XCTAssertEqual(back(now - 200, now), say("3m ago", "3 分钟前")); XCTAssertEqual(back(now - 7300, now), say("2h ago", "2 小时前"))
    }

    // MARK: from the second review

    let cal = Calendar.current
    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))! }
    func loose(_ id: String, _ credits: [Credit]) -> Agent { var a = Agent(id: id, name: id); a.credits = credits; return a }

    func testALapsedCreditIsNeitherSoonNorShown() {
        let now = at(2026, 12, 27, 10), gone = Credit("Gone", "$9", ends: now - 60), live = Credit("Live", "$1", ends: now + 60)
        XCTAssertFalse(Glance.soon(gone, at: now)); XCTAssertFalse(Glance.soon(Credit("x", "1", ends: now), at: now)); XCTAssertTrue(Glance.soon(live, at: now))
        XCTAssertEqual(Agent.purse([loose("g", [gone, live])], at: now).map(\.name), ["Live"])
        XCTAssertEqual(Glance.idle([agent("a", open: true, left: 0.8, read: now), loose("g", [gone])], now: now).title, say("Plenty left", "额度充足"))
        XCTAssertEqual(Glance.of(gone, now: now).detail, say("Expired", "已到期"))
    }
    func testSoonIsSeventyTwoHours() {
        let now = at(2026, 12, 27, 10)
        XCTAssertTrue(Glance.soon(Credit("x", "1", ends: now + 3 * 86400 - 1), at: now)); XCTAssertFalse(Glance.soon(Credit("x", "1", ends: now + 3 * 86400), at: now))
    }
    func testADayNextYearKeepsItsDay() {
        let now = at(2026, 12, 31, 21)
        XCTAssertEqual(day(at(2026, 12, 31, 23), at: now), say("today", "今天")); XCTAssertEqual(day(at(2027, 1, 1, 0, 1), at: now), say("tomorrow", "明天"))
        XCTAssertNotEqual(day(at(2027, 7, 1), at: now), day(at(2027, 7, 31), at: now)); XCTAssertTrue(day(at(2027, 7, 1), at: now).contains("2027"))
        XCTAssertFalse(day(at(2027, 1, 2), at: now).contains("2027")); XCTAssertFalse(day(at(2026, 12, 30), at: now).contains(say("today", "今天")))
    }
    func testTheNumberAndTheRedAgree() {
        let now = Date()
        for i in 0...1000 { let p = Double(i) / 1000; XCTAssertEqual(agent("a", open: true, left: p, read: now).isLow(at: now), Int(percent(p).dropLast())! < 20, percent(p)) }
    }
    func testSomethingFailedIsNotPlenty() {
        let now = Date(), bad = agent("Codex", open: true, jobs: [job(.failed)], left: 0.9, read: now), wait = agent("Claude", open: true, jobs: [job(.asking)], left: 0.9, read: now)
        let w = Glance.idle([bad], now: now)
        XCTAssertEqual(w.title, say("Codex · Task failed", "Codex 有 1 项失败")); XCTAssertEqual(w.dot, .failed); XCTAssertEqual(w.detail, "P")
        XCTAssertEqual(Glance.idle([bad, wait], now: now).dot, .asking, "a question goes first, as in the menu bar"); XCTAssertNil(Glance.idle([agent("a", open: true, left: 0.9, read: now)], now: now).dot)
    }
    /// The part after the name is what the line is about, so it must not be what a long name pushes out.
    func testTheIdleLineKeepsItsPointApartFromTheName() {
        let now = Date(), long = String(repeating: "Long ", count: 20)
        for w in [Glance.idle([agent(long, open: true, jobs: [job(.asking)])], now: now), Glance.idle([agent(long, open: true, jobs: [job(.failed)])], now: now), Glance.idle([agent(long, open: true, left: 0.12, read: now)], now: now), Glance.idle([loose("g", [Credit(long, "$1", ends: now + 60)])], now: now)] {
            XCTAssertEqual(w.name, long); XCTAssertFalse(w.value.isEmpty); XCTAssertFalse(w.name.contains(" · ") || w.value.contains(" · "))
        }
        let least = Glance.idle([agent(long, open: true, left: 0.3, read: now), agent("b", open: true, left: 0.9, read: now)], now: now)
        XCTAssertTrue(least.details.count == 2 && least.details.last!.contains("30%") && !least.details.last!.contains(long))
    }
    func testTheIdleLineIsNeverEmpty() {
        let now = at(2026, 12, 27)
        XCTAssertFalse(Glance.idle([], now: now).name.isEmpty)
        let w = Glance.idle([loose("g", [Credit("Later", "$1", ends: now + 10 * 86400), Credit("Open", "$2")])], now: now)
        XCTAssertEqual(w.title, say("No credits expire soon", "近期没有额度到期")); XCTAssertTrue(w.detail.contains("Later"))
        XCTAssertEqual(Glance.idle([loose("g", [Credit("Open", "$2")])], now: now).detail, "")
    }
    func testAStepWithADotInItIsSaidWhole() {
        let now = Date(); let a = agent("Codex", open: true, jobs: [Job(id: "1", project: "P", step: "Editing Foo · Bar.swift", since: now)], left: 0.4, read: now)
        XCTAssertTrue(Glance.spoken(a, now: now).contains("Foo · Bar")); XCTAssertTrue(Glance.spoken(a, queued: 2, now: now).contains(say("Bar.swift, 2 queued", "Bar.swift，2 项排队中")))
    }
    func testAnOldNumberSaysAboutEverywhere() {
        let now = Date(); var a = agent("w", open: false, left: 0.52, read: now - 20 * 3600)
        XCTAssertEqual(a.share(at: now), "~52%"); XCTAssertEqual(Glance.of(a, now: now).value, say("~52% left", "剩余 ~52%")); XCTAssertFalse(Glance.spoken(a, now: now).contains("~"))
        a.read = now; XCTAssertEqual(a.share(at: now), "52%")
        a.read = now - 600; a.resets = now - 60; XCTAssertNil(a.share(at: now)); XCTAssertNil(a.allowance(at: now)); XCTAssertEqual(Glance.of(a, now: now).value, "")
    }
    func testEachLimitIsAsOldAsItsReading() {
        let now = Date(); var a = agent("c", open: true, left: 0.1, read: now - 60)
        let week = Limit("Weekly", 0.1, resets: now + 86400), five = Limit("5-hour", 0.05, resets: now - 30)
        XCTAssertEqual(a.share(of: week, at: now).text, "10%"); XCTAssertTrue(a.share(of: week, at: now).low)
        XCTAssertEqual(a.share(of: five, at: now).text, "–", "it has started over since"); XCTAssertFalse(a.share(of: five, at: now).low)
        a.read = now - 7 * 3600
        XCTAssertEqual(a.share(of: week, at: now).text, "~10%"); XCTAssertFalse(a.share(of: week, at: now).low, "an old number raises no alarm")
        a.read = now - 600; a.resets = five.resets; XCTAssertTrue(a.isStale(at: now)); XCTAssertEqual(a.share(of: week, at: now).text, "10%", "the short window started over, the long one did not"); XCTAssertTrue(a.share(of: week, at: now).low)
        a.read = nil; XCTAssertEqual(a.share(of: five, at: now).text, "–", "nobody knows when it was read, but it has started over"); XCTAssertEqual(a.share(of: week, at: now).text, "10%")
        a.read = now - 7 * 3600; a.resets = now - 8 * 3600; let past = Limit("Past", 0.44, resets: now - 8 * 3600)
        XCTAssertEqual(a.share(of: past, at: now).text, "~44%", "read after the reset, so it still counts"); XCTAssertEqual(a.share(at: now), "~10%"); XCTAssertFalse(a.isOver(at: now))
        a.read = nil; XCTAssertTrue(a.isOver(at: now)); XCTAssertTrue(a.isStale(at: now)); XCTAssertFalse(a.isLow(at: now)); XCTAssertEqual(Glance.idle([a], now: now).title, Glance.idle([agent("a", open: true, left: 0.1, read: now - 7 * 3600)], now: now).title, "the idle line goes by the same rule")
        XCTAssertEqual(Glance.aloud("~10%"), say("about 10%", "约 10%"))
    }
    func testFeedDropsLapsedAndDuplicateNames() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), now = Date().timeIntervalSince1970
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"id":"oa","name":"OA","credits":[{"name":"Gift","left":"$1","ends":\#(now + 60)},{"name":"Gift","left":"$9","ends":\#(now + 90)},{"name":"Gone","left":"$3","ends":\#(now - 5)}]}"#.utf8).write(to: folder.appendingPathComponent("a.json"))
        try Data(#"{"id":"cl","name":"CL","credits":[{"name":"Gift","left":"$2","ends":\#(now + 120)}]}"#.utf8).write(to: folder.appendingPathComponent("b.json"))
        var feed = Feed(); XCTAssertEqual(Agent.purse(feed.agents(in: folder)).map(\.id), ["oa/Gift", "cl/Gift"])
    }
}
