import XCTest
@testable import CrewbarCore

final class SiteTests: XCTestCase {
    private func left(_ s: String) -> [Int]? { Site.read(s)?.limits.map { Int(($0.left * 100).rounded()) } }
    func testReadsWhatSaysWhatItIs() {
        XCTAssertEqual(left("Usage\nCurrent usage\n12% used\nResets at 5:00 PM\nWeekly limit\n40% used"), [88, 60])
        XCTAssertEqual(Site.read("Current window\n12% used\nWeekly limit\n40% used")?.limits.map(\.name), ["Current window", "Weekly limit"]); XCTAssertEqual(Site.read("标准套餐 已用 9,000/10,000")?.limits[0].name, "标准套餐")
        XCTAssertEqual(left("每周限额\n已使用 7%"), [93]); XCTAssertEqual(left("剩余 30%"), [30]); XCTAssertEqual(left("标准套餐 已用 9,000/10,000"), [10])
        XCTAssertEqual(left("可用积分\n350 / 1,000"), [35]); XCTAssertEqual(left("Premium requests\n33.4%\nused"), [67]); XCTAssertEqual(left("已使用 ０"), nil)
    }
    /// As it stood on the page on January 1, 2027.
    func testGeminiAsItIs() {
        let cal = Calendar.current, now = cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 8, minute: 24))!
        let l = Site.gemini.read("Updated just now\nCurrent usage\ninfo\n1% used\nResets at 10:38 AM\nWeekly limit\nResets Jan 3 at 10:38 PM\n3% used\nUsage settings\nExtra usage", at: now)!.limits
        XCTAssertEqual(l.map(\.name), [say("5-hour", "5 小时"), say("Weekly", "每周")]); XCTAssertEqual(l.map { Int(($0.left * 100).rounded()) }, [99, 97]); XCTAssertEqual(l.map(\.lasts), [18000, 604800])
        XCTAssertEqual(l.map(\.resets), [cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 10, minute: 38)), cal.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 22, minute: 38))])
    }
    func testWhenItStartsOver() {
        let cal = Calendar.current, now = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 20))!
        func at(_ s: String) -> String? { Site.resets(s, at: now).map { let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: $0); return "\(c.year!)-\(c.month!)-\(c.day!) \(c.hour!):\(c.minute!)" } }
        for (s, want) in [("Resets at 12:05 AM", "2027-1-1 0:5"), ("resets at 9:30 pm", "2026-12-31 21:30"), ("将于 22:38 重置", "2026-12-31 22:38"), ("下午10:38 重置", "2026-12-31 22:38"), ("1月3日 上午8:00重置", "2027-1-3 8:0"), ("中午12:10 重置", "2027-1-1 12:10"), ("凌晨1:00 刷新", "2027-1-1 1:0")] { XCTAssertEqual(at(s), want, s) }
        for s in ["10:38 AM", "Resets soon", "Resets at 25:00", "Resets at 13:00 PM", "Resets Mar 3 at 10:00 AM"] { XCTAssertNil(at(s), s) }
    }
    func testNeverGuesses() {
        for s in ["", "50% off this week", "350 / 1000", "2026/12/31", "已用 2026/12/31", "12 积分", "已用 1200/1000", "used 120%", "used 10% left 90%", "已用 剩余 5/10", "Save 20%\nUpgrade now", "used 5% to 9%", "9.9 used"] { XCTAssertNil(Site.read(s), s) }
        XCTAssertNil(Site.read((0..<20).map { "row \($0)\n\($0)% used" }.joined(separator: "\n")))
    }
    func testOnlyOnItsOwnPage() {
        XCTAssertTrue(Site.gemini.here(URL(string: "https://gemini.google.com/usage?hl=en"))); XCTAssertTrue(Site.gemini.here(URL(string: "https://gemini.google.com/u/1/usage"))); XCTAssertTrue(Site.copilot.here(URL(string: "https://github.com/settings/copilot/features/")))
        for u in ["http://gemini.google.com/usage", "https://gemini.google.com/app", "https://gemini.google.com.evil.example/usage", "https://accounts.google.com/usage", "https://gemini.google.com/app/usage"] { XCTAssertFalse(Site.gemini.here(URL(string: u)), u) }
        XCTAssertFalse(Site.gemini.here(nil))
        XCTAssertTrue(Site.workbuddy.door(URL(string: "https://www.codebuddy.cn/login?x=1"))); XCTAssertTrue(Site.gemini.door(URL(string: "https://accounts.google.com/v3/signin"))); XCTAssertFalse(Site.gemini.door(URL(string: "https://gemini.google.com/app")))
        XCTAssertEqual(Set(Site.allCases.map(\.room)).count, Site.allCases.count); for x in Site.allCases { XCTAssertTrue(x.here(x.page)) }
    }
    func testKnowsWhenNobodyIsSignedIn() {
        XCTAssertTrue(Site.asks("豆包\n 登录 \n下载")); XCTAssertTrue(Site.asks("Sign in")); XCTAssertFalse(Site.asks("退出登录\n最近登录：今天\nYou can sign in on two devices"))
    }
    func testLandsOnItsRing() {
        var g = Agent(id: "gemini", name: "Gemini"); g.found = true; g.blind = true; let now = Date(), r = Site.read("Now\n10% used\nWeek\n60% used", at: now)!
        let a = Site.fill([g], with: [.gemini: r, .workbuddy: r]); XCTAssertEqual(a.map(\.id), ["gemini", "workbuddy"]); XCTAssertEqual(a[0].left!, 0.4, accuracy: 0.001); XCTAssertEqual(a[0].read, now); XCTAssertFalse(a[0].found)
        g.left = 0.9; g.read = now + 60; XCTAssertEqual(Site.fill([g], with: [.gemini: r])[0].left, 0.9)
    }
}
