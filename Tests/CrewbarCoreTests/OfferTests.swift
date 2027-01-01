import XCTest
@testable import CrewbarCore

final class OfferTests: XCTestCase {
    func testEveryPlaceHasASecurePageAndWords() {
        let (again, once) = Offer.all(now: Offer.checked), all = again + once
        XCTAssertFalse(again.isEmpty); XCTAssertFalse(once.isEmpty)
        for o in all { XCTAssertEqual(o.page.scheme, "https", o.name); XCTAssertNotNil(o.page.host); XCTAssertFalse(o.gives.isEmpty); XCTAssertNil(o.page.user) }
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
    }
    func testAnOfferThatEndedIsNotListed() {
        let end = Offer.checked
        XCTAssertFalse(Offer.open([Offer("a", "b", "https://example.com", ends: end)], now: end + 1).contains { $0.name == "a" })
        XCTAssertEqual(Offer.open([Offer("a", "b", "https://example.com", ends: end)], now: end - 1).count, 1)
    }
    private func read(_ offers: String, checked: String = "2026-12-30", version: Int = 1) -> Offer.List? { Offer.List.read(Data(#"{"version":\#(version),"checked":"\#(checked)","offers":[\#(offers)]}"#.utf8), now: Offer.checked + 5 * 86400) }
    private let good = #"{"kind":"again","name":"A","gives":"5 a day","page":"https://a.example.com/x"}"#

    /// What goes on the net is the same as what comes with the app, until one of them is changed.
    func testTheFileSaysWhatTheAppSays() throws {
        let f = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("token-hunter.json")
        let l = try XCTUnwrap(Offer.List.read(Data(contentsOf: f), now: Offer.checked)); XCTAssertEqual(l, Offer.shipped)
    }
    func testTakesOnlyPlainWordsAndSecurePages() {
        XCTAssertEqual(read(good)?.all.count, 1)
        for bad in ["http://a.example.com", "https://me:x@a.example.com", "https://a.example.com:8443/x", "file:///etc/hosts", "javascript:alert(1)", "https://localhost/x", "https://10.0.0.1/x", "https://аpple.com/x", "x-apple.systempreferences:x", "", "https://"] {
            XCTAssertNil(read(#"{"kind":"again","name":"A","gives":"g","page":"\#(bad)"}"#), bad)
        }
        for (name, gives) in [("", "g"), ("A", " "), (String(repeating: "n", count: 41), "g"), ("A", String(repeating: "g", count: 91)), ("A\\nB", "g"), ("A\\u202eB", "g")] { XCTAssertNil(read(#"{"kind":"again","name":"\#(name)","gives":"\#(gives)","page":"https://a.example.com"}"#), name + gives) }
        XCTAssertNil(read(#"{"kind":"again","name":"A","gives":"g","page":"https://a.example.com","ends":"soon"}"#)); XCTAssertNil(read(#"{"kind":"else","name":"A","gives":"g","page":"https://a.example.com"}"#))
    }
    func testOneBadRowDoesNotTakeTheOthers() { XCTAssertEqual(read(#"{"kind":7},5,\#(good),\#(good),{"kind":"once","name":"B","gives":"g","page":"http://b.example.com"}"#)?.all.map(\.name), ["A"]) }
    func testWhatIsNoList() {
        XCTAssertNil(read(good, version: 2)); XCTAssertNil(read("")); XCTAssertNil(Offer.List.read(Data("<html>".utf8))); XCTAssertNil(Offer.List.read(Data(count: 300_000)))
        for d in ["2026-13-01", "2026-02-30", "yesterday", "2027-06-01"] { XCTAssertNil(read(good, checked: d), d) }
    }
    func testSaysWhatIsNew() throws {
        let old = try XCTUnwrap(read(good + #",{"kind":"once","name":"B","gives":"g","page":"https://b.example.com"}"#))
        let new = try XCTUnwrap(read(good.replacingOccurrences(of: "5 a day", with: "9 a day") + #",{"kind":"once","name":"C","gives":"g","page":"https://c.example.com"},{"kind":"once","name":"D","gives":"g","page":"https://d.example.com","ends":"2026-12-29"}"#))
        let n = new.news(since: old, now: Offer.checked + 5 * 86400); XCTAssertEqual(n.added, ["C"]); XCTAssertEqual(n.changed, ["A"])
        let none = old.news(since: old); XCTAssertTrue(none.added.isEmpty && none.changed.isEmpty)
    }
    /// December 31 counts in full in Beijing, wherever the Mac is.
    func testTencentLastsThroughTheThirtyFirstInBeijing() {
        let end = 1_798_732_800.0, has = { (t: Double) in Offer.all(now: Date(timeIntervalSince1970: t)).once.contains { $0.page.host == "cloud.tencent.com" } }
        XCTAssertTrue(has(end - 1)); XCTAssertFalse(has(end))
        let all = Offer.all(now: Date(timeIntervalSince1970: end - 1)); XCTAssertEqual(all.again.count + all.once.count, 9)
    }
}
