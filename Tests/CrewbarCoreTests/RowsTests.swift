import XCTest
@testable import CrewbarCore

final class RowsFairTests: XCTestCase {
    func testAFifthRingNeverGetsARowToItself() {
        XCTAssertEqual((1...5).map { Rows.fair($0) }, [1, 2, 3, 4, 5])
        XCTAssertEqual(Rows.cut(Array(1...5), by: Rows.fair(5)).map(\.count), [5])
    }
    func testMoreThanFiveAreSharedOutAndNoRowHasJustOne() {
        XCTAssertEqual(Rows.cut(Array(1...6), by: Rows.fair(6)).map(\.count), [3, 3])
        XCTAssertEqual(Rows.cut(Array(1...7), by: Rows.fair(7)).map(\.count), [4, 3])
        XCTAssertEqual(Rows.cut(Array(1...9), by: Rows.fair(9)).map(\.count), [5, 4])
        XCTAssertEqual(Rows.cut(Array(1...11), by: Rows.fair(11)).map(\.count), [4, 4, 3])
        for n in 2...40 { let rows = Rows.cut(Array(0..<n), by: Rows.fair(n)).map(\.count); XCTAssertGreaterThan(rows.last!, 1, "\(n)"); XCTAssertLessThanOrEqual(rows[0], 5, "\(n)"); if n <= 20 { XCTAssertEqual(rows.count, (n + 4) / 5, "\(n)") } }
        XCTAssertEqual(Rows.cut(Array(1...21), by: Rows.fair(21)).map(\.count), [3, 3, 3, 3, 3, 3, 3])          // five rows would leave one alone, and so would six
        XCTAssertEqual(Rows.fair(0), 1)
    }
    func testTheMenuOpensUnderItsButtonWhileThereIsRoom() {
        XCTAssertEqual(Rows.hang(under: 400, over: 432, height: 300, floor: 4, ceiling: 700), 400)
        XCTAssertEqual(Rows.hang(under: 304, over: 336, height: 300, floor: 4, ceiling: 700), 304)          // just fits
    }
    func testWhereTheScreenEndsFirstItOpensOverTheButton() {
        XCTAssertEqual(Rows.hang(under: 150, over: 182, height: 300, floor: 4, ceiling: 700), 482)          // its bottom sits on the button's top
    }
    func testWithNoRoomEitherWayItTakesAllThereIs() {
        XCTAssertEqual(Rows.hang(under: 150, over: 182, height: 600, floor: 4, ceiling: 700), 604)          // all of it on the screen
        XCTAssertEqual(Rows.hang(under: 150, over: 182, height: 900, floor: 4, ceiling: 700), 700)          // taller than the screen: from the top, and only then does it scroll
    }
}
