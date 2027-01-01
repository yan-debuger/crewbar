import XCTest
@testable import CrewbarCore

final class ShortcutTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    func testOneAllowsAndZeroDoesNot() {
        XCTAssertEqual(Shortcut.read(nil, or: .yes)?.name, "1"); XCTAssertEqual(Shortcut.read(nil, or: .no)?.name, "0")
        XCTAssertTrue(Shortcut.yes.hears(18, [])); XCTAssertTrue(Shortcut.yes.hears(83, []), "the number pad too"); XCTAssertTrue(Shortcut.no.hears(82, []))
        XCTAssertFalse(Shortcut.yes.hears(18, .shift)); XCTAssertFalse(Shortcut.yes.hears(18, .command)); XCTAssertFalse(Shortcut.yes.hears(29, []))
    }
    func testItIsKeptAndReadBack() {
        for s in [Shortcut.yes, Shortcut(code: 0, mods: [.control, .option], label: "a"), Shortcut(code: 96, label: ""), Shortcut(code: 83, label: "1")] { XCTAssertEqual(Shortcut.read(s.line, or: .no), s) }
        XCTAssertNil(Shortcut.read("", or: .yes), "none at all")
        for bad in ["x", "18", "18 0", "999 0 A", "18 99 1", "36 0 x", "12 8 Q", "18 0 long one"] { XCTAssertEqual(Shortcut.read(bad, or: .yes), .yes, bad) }
    }
    func testNames() {
        XCTAssertEqual(Shortcut(code: 0, mods: [.command, .control, .shift, .option], label: "a").name, "⌃⌥⇧⌘A")
        XCTAssertEqual(Shortcut(code: 96, label: "\u{F708}").name, "F5"); XCTAssertEqual(Shortcut(code: 83, label: "1"), .yes)
    }
    func testSomeKeysStayWhatTheyAre() {
        for c in [36, 48, 49, 51, 53, 123, 126] { XCTAssertNotNil(Shortcut(code: c, label: "x").refused, "\(c)") }
        XCTAssertNotNil(Shortcut(code: 8, mods: .command, label: "c").refused); XCTAssertNotNil(Shortcut(code: 6, mods: [.command, .shift], label: "z").refused)
        XCTAssertNil(Shortcut(code: 8, mods: [.command, .control], label: "c").refused); XCTAssertNil(Shortcut.yes.refused); XCTAssertNil(Shortcut(code: 16, label: "y").refused)
    }
    func testItKeepsOutOfTheWayOfTyping() {
        let long = now - 60
        XCTAssertTrue(Shortcut.yes.counts(age: 5, lastKey: long, lastAnswer: .distantPast, now: now))
        XCTAssertFalse(Shortcut.yes.counts(age: 5, lastKey: now - 0.4, lastAnswer: .distantPast, now: now), "in the middle of a number")
        XCTAssertFalse(Shortcut.yes.counts(age: 5, lastKey: now - 1.9, lastAnswer: long, now: now))
        XCTAssertTrue(Shortcut.yes.counts(age: 5, lastKey: now - 2, lastAnswer: long, now: now))
        XCTAssertFalse(Shortcut.yes.counts(age: 0.3, lastKey: long, lastAnswer: long, now: now), "meant for what stood here before")
        XCTAssertTrue(Shortcut.no.counts(age: 5, lastKey: now - 0.4, lastAnswer: now - 0.4, now: now), "let go too early, and pressed again")
        XCTAssertFalse(Shortcut(code: 0, mods: .option, label: "a").counts(age: 5, lastKey: now - 0.4, lastAnswer: long, now: now), "Option writes too")
        XCTAssertTrue(Shortcut(code: 0, mods: .control, label: "a").counts(age: 0, lastKey: now, lastAnswer: long, now: now)); XCTAssertTrue(Shortcut(code: 96, label: "").counts(age: 0, lastKey: now, lastAnswer: long, now: now))
    }
}
