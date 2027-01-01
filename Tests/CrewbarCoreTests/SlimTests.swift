import XCTest
@testable import CrewbarCore

final class SlimTests: XCTestCase {
    /// Same line, only with long texts cut: every text that comes out is how the real one begins.
    func testCutLinesSayTheSameOnlyShorter() throws {
        var dice = SplitTests.Dice(s: 77)
        let bits = ["a", "é", "你", "😀", "\"", "\\", "\n", "{\"type\":\"user\"}", "\\\"", "\u{1}", ":", ",", "]", "}"]
        func text() -> String { let n = Bool.random(using: &dice) ? Int.random(in: 0...20, using: &dice) : Int.random(in: 300...3000, using: &dice); return (0..<n).map { _ in Int.random(in: 0...3, using: &dice) == 0 ? bits.randomElement(using: &dice)! : "x" }.joined() }
        func thing(_ deep: Int) -> Any {
            switch Int.random(in: 0...(deep > 3 ? 1 : 4), using: &dice) { case 0, 1: return text(); case 2: return Int.random(in: 0...9, using: &dice)
            case 3: return (0..<3).map { _ in thing(deep + 1) }; default: return Dictionary(uniqueKeysWithValues: (0..<3).map { ("k\($0)", thing(deep + 1)) }) }
        }
        func same(_ a: Any, _ b: Any) -> Bool {
            if let a = a as? String, let b = b as? String { return a == b || a.utf8.count > 256 && a.utf8.starts(with: b.utf8) }
            if let a = a as? [Any], let b = b as? [Any] { return a.count == b.count && zip(a, b).allSatisfy(same) }
            if let a = a as? [String: Any], let b = b as? [String: Any] { return a.count == b.count && a.allSatisfy { k, v in b[k].map { same(v, $0) } ?? false } }
            return (a as? NSNumber) == (b as? NSNumber)
        }
        var cut = 0
        for _ in 0..<1500 {
            let whole = try JSONSerialization.data(withJSONObject: ["a": thing(0), "b": thing(0), "c": text()], options: .withoutEscapingSlashes), short = ClaudeLog.slim(whole)
            if short.count < whole.count { cut += 1 }
            XCTAssertTrue(same(try JSONSerialization.jsonObject(with: whole), try JSONSerialization.jsonObject(with: short)))
        }
        XCTAssertGreaterThan(cut, 300)
        for bad in ["\"", String(repeating: "x", count: 5000) + "\"abc", "{\"a\":\"" + String(repeating: "\\", count: 5000)] { XCTAssertEqual(ClaudeLog.slim(Data(bad.utf8)), Data(bad.utf8)) }          // half a line stays as it is
    }

    func testLanguageFollowsTheMac() {
        for (list, zh) in [(["zh-Hans-CA", "en-CA"], true), (["en-US", "zh-Hans"], false), (["zh-Hant-TW"], true), (["fr-FR"], false), (["ja-JP", "zh-Hans", "en"], true), ([], false)] { XCTAssertEqual(readsChinese(list), zh, "\(list)") }
    }
}
