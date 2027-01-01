import XCTest
@testable import CrewbarCore

final class PageTests: XCTestCase {
    func testAllBarsCountTogether() {
        XCTAssertEqual(Reading.page(["标准套餐 已用 9,000/9,000", "活动赠送额度 已用 400/400", "活动赠送额度 已用 200/200"])?.limits.first?.left, 0)
        XCTAssertEqual(Reading.page(["标准套餐 已用 4,500/9,000", "加油包 已用 0/1,000"])!.limits[0].left, 0.55, accuracy: 0.0001)
        XCTAssertEqual(Reading.page(["标准套餐 已用 12.5 / 100"])!.limits[0].left, 0.875, accuracy: 0.0001)
    }
    func testOtherBarsAreNoAllowance() {
        XCTAssertNil(Reading.page([])); XCTAssertNil(Reading.page(["正在上传 40%", "", "已用 5/0"])); XCTAssertNil(Reading.page(["已用 5/10 天前"]))
        XCTAssertEqual(Reading.page(["正在上传 3/9", "标准套餐 已用 25/100"])?.limits.first?.left, 0.75)
    }
    func testNeverMoreThanAll() { XCTAssertEqual(Reading.page(["标准套餐 已用 120/100"])?.limits.first?.left, 0) }
    func testHintTakesTheLine() {
        var a = Agent(id: "doubao", name: "D"); a.blind = true; a.open = true
        XCTAssertTrue(Glance.of(a).detail.contains(say("Doesn’t share its allowance", "未提供额度查询")))
        a.hint = "打开它的用量页就能读到"; XCTAssertTrue(Glance.of(a).detail.contains(a.hint!)); XCTAssertTrue(a.isMute())
        a.left = 0; a.read = Date(); XCTAssertFalse(Glance.of(a).detail.contains(a.hint!)); XCTAssertFalse(a.isMute())
    }
}
