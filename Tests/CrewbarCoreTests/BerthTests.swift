import XCTest
@testable import CrewbarCore

final class BerthTests: XCTestCase {
    private let room = CGRect(x: 0, y: 60, width: 1440, height: 800), size = CGSize(width: 64, height: 300)
    private func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }

    func testStaysWhereYouLetGo() {
        let r = at(500, 200), b = Berth(r, in: room)
        XCTAssertNil(b.side); XCTAssertEqual(b.rect(size, in: room), r)
    }
    func testNearASideItGoesThere() {
        XCTAssertEqual(Berth(at(30, 200), in: room).rect(size, in: room), at(8, 200))
        XCTAssertEqual(Berth(at(1440 - 64 - 39, 200), in: room).rect(size, in: room), at(1440 - 72, 200))
        XCTAssertNil(Berth(at(1440 - 64 - 40, 200), in: room).side)
        XCTAssertEqual(Berth(at(1420, 200), in: room).side, .right, "pushed half over the edge")
    }
    func testNeverOffTheScreen() {
        for r in [at(600, -900), at(600, 4000), at(-500, 100), at(9000, 100)] { XCTAssertTrue(room.contains(Berth(r, in: room).rect(size, in: room))) }
        let small = CGRect(x: 0, y: 0, width: 800, height: 500)
        XCTAssertTrue(small.contains(Berth(at(1300, 500), in: room).rect(size, in: small)), "the big screen is gone")
        XCTAssertEqual(Berth(at(500, 200), in: room).rect(CGSize(width: 64, height: 2000), in: room).minY, room.minY + 8)
    }
    func testRemembered() throws {
        let b = Berth(at(500, 200), in: room)
        XCTAssertEqual(try JSONDecoder().decode(Berth.self, from: JSONEncoder().encode(b)), b)
    }
    // A card: 336 wide, hung from its top left corner, as tall as what it says.
    func testACardStaysWhereYouLetGo() {
        let c = CGPoint(x: 500, y: 600), b = Berth(corner: c, width: 336, in: room)
        XCTAssertNil(b.side); XCTAssertEqual(b.corner(width: 336, height: 180, in: room), c); XCTAssertEqual(b.corner(width: 336, height: 320, in: room), c)          // it grows downwards, the corner stays
    }
    func testACardNearASideGoesThere() {
        let right = Berth(corner: CGPoint(x: 1440 - 336 - 20, y: 700), width: 336, in: room), left = Berth(corner: CGPoint(x: 12, y: 300), width: 336, in: room)
        XCTAssertEqual(right.side, .right); XCTAssertEqual(right.corner(width: 336, height: 200, in: room), CGPoint(x: 1440 - 8 - 336, y: 700))
        XCTAssertEqual(left.side, .left); XCTAssertEqual(left.corner(width: 336, height: 200, in: room), CGPoint(x: 8, y: 300))
        XCTAssertEqual(Berth(corner: CGPoint(x: 1500, y: 700), width: 336, in: room).side, .right)          // pulled past the edge is meant the same
    }
    func testAllOfACardStaysOnTheScreen() {
        let low = Berth(corner: CGPoint(x: 500, y: 100), width: 336, in: room)          // let go near the bottom
        XCTAssertEqual(low.corner(width: 336, height: 240, in: room).y, 60 + 8 + 240)    // lifted until its last line is there
        XCTAssertEqual(low.corner(width: 336, height: 20, in: room).y, 100)
        let high = Berth(corner: CGPoint(x: 500, y: 2000), width: 336, in: room)
        XCTAssertEqual(high.corner(width: 336, height: 240, in: room).y, 860 - 8)
        XCTAssertEqual(low.corner(width: 336, height: 5000, in: room).y, 860 - 8)       // taller than the screen: its top is what is read first
    }
    func testACardKeepsItsSideOnAnotherScreen() throws {
        let b = try JSONDecoder().decode(Berth.self, from: JSONEncoder().encode(Berth(corner: CGPoint(x: 1440 - 336 - 8, y: 760), width: 336, in: room)))
        let small = CGRect(x: 0, y: 0, width: 1280, height: 720), c = b.corner(width: 336, height: 200, in: small)
        XCTAssertEqual(c.x, 1280 - 8 - 336); XCTAssertTrue(c.y <= 720 - 8 && c.y - 200 >= 8)
    }
    // The panel: 336 wide. Let go at a side it leaves the rings there, 64 wide, one above the other.
    func testAPanelLetGoAtASideLeavesTheRingsThere() {
        let panel = CGRect(x: 900, y: 400, width: 336, height: 380)
        XCTAssertEqual(Berth.folded(panel, hand: 1440 - 39, to: size, in: room), CGRect(x: 1440 - 8 - 64, y: 780 - 300, width: 64, height: 300))          // their top where the panel's was
        XCTAssertEqual(Berth.folded(panel.offsetBy(dx: -1100, dy: 0), hand: 20, to: size, in: room), CGRect(x: 8, y: 480, width: 64, height: 300))
        XCTAssertEqual(Berth.folded(panel.offsetBy(dx: 400, dy: 0), hand: 1439, to: size, in: room)?.minX, 1440 - 8 - 64, "pushed half over the edge")
    }
    func testAPanelLetGoAnywhereElseLeavesNothing() {
        XCTAssertNil(Berth.folded(CGRect(x: 500, y: 400, width: 336, height: 380), hand: 700, to: size, in: room))
        XCTAssertNil(Berth.folded(CGRect(x: 1440 - 336 - 20, y: 480, width: 336, height: 380), hand: 1440 - 60, to: size, in: room), "the panel is at the side, the hand is not: under the icon it hangs that close anyway")
        XCTAssertNil(Berth.folded(CGRect(x: 900, y: 400, width: 336, height: 380), hand: 1440 - 40, to: size, in: room))
    }
    func testTheRingsAPanelLeavesAreAllOnTheScreen() {
        let low = Berth.folded(CGRect(x: 1440 - 336 - 8, y: 20, width: 336, height: 200), hand: 1430, to: size, in: room), high = Berth.folded(CGRect(x: 1440 - 336 - 8, y: 700, width: 336, height: 400), hand: 1430, to: size, in: room)
        XCTAssertEqual(low?.minY, 60 + 8); XCTAssertEqual(high?.maxY, 860 - 8)
    }
    func testTheRingsGoBackUnderTheIcon() {
        let panel = CGRect(x: 1440 - 40 - 336, y: 855 - 420, width: 336, height: 420)          // as it hangs from the icon
        XCTAssertTrue(Berth.back(at(1200, 540), under: panel, in: room)); XCTAssertTrue(Berth.back(at(1100, 700), under: panel, in: room), "pulled up past the menu bar")
        XCTAssertFalse(Berth.back(at(1200, 500), under: panel, in: room), "not far enough up")
        XCTAssertFalse(Berth.back(at(900, 540), under: panel, in: room), "beside it")
        XCTAssertFalse(Berth.back(at(1440 - 72, 552), under: panel, in: room), "at the side, right at the top: that is the side")
    }
    func testSlipsAwayOnlyWhereTheScreenEnds() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900), next = CGRect(x: 1440, y: 100, width: 1920, height: 1080)
        XCTAssertTrue(Berth.ends(.right, of: screen, room: room, others: []))
        XCTAssertFalse(Berth.ends(.right, of: screen, room: room, others: [next])); XCTAssertTrue(Berth.ends(.left, of: screen, room: room, others: [next]))
        XCTAssertFalse(Berth.ends(.left, of: screen, room: CGRect(x: 70, y: 0, width: 1370, height: 875), others: []), "the Dock is there")
        XCTAssertTrue(Berth.ends(.right, of: screen, room: room, others: [CGRect(x: 1440, y: 2000, width: 100, height: 100)]), "not beside it")
    }
}
