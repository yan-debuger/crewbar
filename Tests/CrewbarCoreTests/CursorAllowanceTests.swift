import XCTest
@testable import CrewbarCore

final class CursorAllowanceTests: XCTestCase {
    private let folder = "/Users/a/Library/Application Support/Crewbar/programs/cursor"
    /// What `cursor-agent` 2026.12.23 really wrote: asking to be trusted, ready, its menu open on /usage, the answer. Only the path is made up.
    private static let real = [
        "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"].map { try! (NSData(base64Encoded: $0)!).decompressed(using: .zlib) as Data }
    private func upTo(_ n: Int) -> Data { Self.real.prefix(n).reduce(Data(), +) }
    private func screen(_ s: String) -> Data { Data(s.replacingOccurrences(of: "\n", with: "\r\n").utf8) }
    private let clear = "\u{1B}[2J\u{1B}[H"
    private func trust(_ f: String) -> String { "  │  Do you trust the contents of this directory?   │\n  │     │\n  │    \u{1B}[1m\(f)\u{1B}[22m    │\n  │     │\n  │  ▶ [a] Trust this workspace   │\n  │    [q] Quit   │\n" }
    private let ready = "  Cursor Agent\n\n  → Plan, search, build anything\n\n  Auto\n"
    private let menu = "  Cursor Agent\n\n  → /usage\n\n   → /usage  Show plan and on-demand usage\n     /context  Show context usage breakdown\n"
    private func usage(_ n: Int, _ ends: String = "Dec 30") -> String { " \u{1B}[1mUsage\u{1B}[22m • Super      Resets \(ends)\n Monthly plan and on-demand usage\n\n Category  Current  Usage\n Included  \(n)% used  ███░░\n  Auto  \(n + 2)% used  ███░░\n  API  0% used  ░░░\n On-Demand  $0  ———\n\n View in dashboard: cursor.com/dashboard?tab=usage\n" }

    func testTheRealThingFromEndToEnd() throws {
        XCTAssertEqual(Reading.typeCursor(upTo(1), typed: [], in: folder), "a")
        XCTAssertNil(Reading.typeCursor(upTo(1), typed: ["a"], in: folder), "asked once, not twice")
        XCTAssertEqual(Reading.typeCursor(upTo(2), typed: ["a"], in: folder), "/usage")
        XCTAssertNil(Reading.typeCursor(upTo(2), typed: ["a", "/usage"], in: folder), "the menu is not there yet")
        XCTAssertEqual(Reading.typeCursor(upTo(3), typed: ["a", "/usage"], in: folder), "\r")
        XCTAssertNil(Reading.typeCursor(upTo(3), typed: ["a", "/usage", "\r"], in: folder)); XCTAssertFalse(Reading.cursorIsDone(upTo(3)))
        XCTAssertTrue(Reading.cursorIsDone(upTo(4)))
        let r = try XCTUnwrap(Reading.cursor(upTo(4))); XCTAssertEqual(r.limits.map { Int(($0.left * 100).rounded()) }, [60, 60, 100])
    }
    /// It arrives in pieces, cut anywhere. No piece may make us press Return before the menu is up, or trust anything else.
    func testCutAnywhereItNeverTypesTooSoon() {
        let all = upTo(4), menuUp = upTo(2).count
        for n in stride(from: 0, to: all.count, by: 37) {
            let part = all.prefix(n)
            if n <= menuUp { XCTAssertNotEqual(Reading.typeCursor(Data(part), typed: ["a", "/usage"], in: folder), "\r", "\(n)") }
            XCTAssertNotEqual(Reading.typeCursor(Data(part), typed: [], in: "/Users/a/Work"), "a", "\(n)")
        }
    }
    func testTrustsNoFolderButOurs() {
        XCTAssertEqual(Reading.typeCursor(screen(trust(folder)), typed: [], in: folder), "a")
        XCTAssertNil(Reading.typeCursor(screen(trust(folder)), typed: [], in: "/Users/a/Work"))
        XCTAssertNil(Reading.typeCursor(screen(trust(folder + "/more")), typed: [], in: folder))
        XCTAssertNil(Reading.typeCursor(screen(trust("/tmp/other").replacingOccurrences(of: "  │  ▶", with: "  │    config: \(folder)\n  │  ▶")), typed: [], in: folder), "our path is on the screen, the question is about another")
        XCTAssertNil(Reading.typeCursor(screen(trust(folder).replacingOccurrences(of: "▶ [a]", with: "  [a]")), typed: [], in: folder))
    }
    /// Return on a word it does not take for a command would be a question to a model.
    func testNeverSendsTheWordAsAQuestion() {
        func next(_ s: String) -> String? { Reading.typeCursor(screen(s), typed: ["/usage"], in: folder) }
        XCTAssertEqual(next(ready + clear + menu), "\r")
        XCTAssertNil(next(ready + clear + menu + clear + "  Cursor Agent\n\n  → /usage\n"), "the menu has closed again")
        XCTAssertNil(next(menu + clear + "  → /usage\n  No matching commands\n"))
        XCTAssertNil(next("  → /usage\n\n  /usage  Show plan and on-demand usage\n"), "a help text, not the menu")
        XCTAssertNil(next("  → /usage\n\n     /usage  Show plan and on-demand usage\n   → /context  Show context usage breakdown\n"), "another command is chosen")
        XCTAssertNil(next("  → tell me /usage\n\n   → /usage  Show plan and on-demand usage\n"))
    }
    func testTypesOnlyAtAnEmptyPrompt() {
        func next(_ s: String) -> String? { Reading.typeCursor(screen(s), typed: [], in: folder) }
        XCTAssertEqual(next(ready), "/usage")
        for s in ["  Press any key to log in...\n", ready + clear + "  Press any key to log in...\n", "  Choose a model\n\n  → Auto\n    Composer\n", ready + clear + "  Choose a model\n\n  → Auto\n", "  → my own words\n", "  Choose a sign-in method\n  ▶ Sign in with Grok Build\n"] { XCTAssertNil(next(s), s) }
        XCTAssertNil(Reading.typeCursor(Data(), typed: [], in: folder))
    }
    func testScreenForgetsWhatWasWiped() {
        func lines(_ s: String) -> [String] { Array(Screen(Data(s.utf8)).lines.prefix(4)) }
        XCTAssertEqual(lines("one\r\ntwo\r\n\u{1B}[1A\u{1B}[2Kthree"), ["one", "three", "", ""])
        XCTAssertEqual(lines("abcdef\u{1B}[3D\u{1B}[KX"), ["abcX", "", "", ""]); XCTAssertEqual(lines("abc\u{1B}[2;3Hx\u{1B}[HZ"), ["Zbc", "x", "", ""])
        XCTAssertEqual(lines("\u{1B}]0;title\u{7}a\u{1B}]11;?\u{1B}\\b\u{1B}[38;5;233mc"), ["abc", "", "", ""])
        XCTAssertEqual(lines("a\u{1B}["), ["a", "", "", ""]); XCTAssertEqual(lines("a\u{1B}"), ["a", "", "", ""])
        let many = (0..<70).map { "l\($0)" }.joined(separator: "\r\n"); XCTAssertEqual(Screen(Data(many.utf8)).lines.last, "l69"); XCTAssertEqual(Screen(Data(many.utf8)).lines.first, "l20")
        for s in ["\u{1B}[99999;99999H\u{1B}[Jx", "\u{1B}[0A\u{1B}[9999C\u{1B}[1Kyy\u{1B}[1J", String(repeating: "w", count: 400) + "\u{1B}[2K\u{1B}[J⏳⏳", "\u{1B}[-3;xH\t\t\u{8}"] { XCTAssertEqual(Screen(Data(s.utf8)).lines.count, 50) }          // nothing it is sent may crash us
        var luck = SystemRandomNumberGenerator()
        for _ in 0..<300 { _ = Screen(Data((0..<400).map { _ in Array("\u{1B}[];?0123456789HJKABCDGm\r\nx⏳".utf8).randomElement(using: &luck)! })).lines }
    }
    func testReadsTheScreen() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-28T04:00:00Z")!
        let r = try XCTUnwrap(Reading.cursor(screen(ready + clear + usage(99) + clear + usage(40)), at: now), "drawn twice, the last one counts")
        XCTAssertEqual(r.limits.map { Int(($0.left * 100).rounded()) }, [60, 58, 100]); XCTAssertEqual(r.limits.map(\.main), [true, false, false])
        let ends = try XCTUnwrap(r.limits[0].resets), c = Calendar.current.dateComponents([.month, .day, .hour], from: ends)
        XCTAssertEqual([c.month, c.day, c.hour], [12, 30, 0]); XCTAssertGreaterThan(ends, now)
        XCTAssertFalse(when(ends, at: now).contains(":"), "it told us the day, so we name no hour")
        let next = try XCTUnwrap(Reading.cursor(screen(usage(5, "Jan 3")), at: now)?.limits[0].resets)
        XCTAssertEqual(Calendar.current.component(.year, from: next), 2027)
        XCTAssertTrue(Reading.cursorIsDone(screen(usage(40))))
    }
    func testAnythingElseIsNoNumber() {
        for s in ["", ready + menu, " Not logged in. Run /login first.\n", " Usage • Enterprise  Resets Dec 30\n Spend  $12\n"] { XCTAssertNil(Reading.cursor(screen(s))) }
        XCTAssertFalse(Reading.cursorIsDone(screen(ready + menu))); XCTAssertTrue(Reading.cursorIsDone(screen("Not logged in. Run /login first.")))
    }
    func testADayOldNumberIsNotShown() {
        let now = Date(); var a = Agent(id: "qwen", name: "Q"); a.left = 0; a.read = now - 5 * 86400; a.open = false
        XCTAssertNil(a.share(at: now)); XCTAssertEqual(a.caption(at: now), say("Not open", "未打开")); XCTAssertFalse(a.isLow(at: now))
        XCTAssertEqual(Glance.of(a, now: now).detail, say("Doesn’t share its allowance · Not open", "未提供额度查询 · 未打开")); XCTAssertFalse(Glance.of(a, now: now).detail.contains(say("reset", "重置")), "nobody said it started over")
        a.read = now - 23 * 3600; XCTAssertEqual(a.share(at: now), "~0%")
        a.resets = now - 60; XCTAssertTrue(Glance.of(a, now: now).detail.contains(say("Allowance reset", "额度已重置")))
        a.left = nil; a.read = nil; a.resets = nil; a.open = true; XCTAssertEqual(a.caption(at: now), say("Open", "已打开")); a.open = nil; XCTAssertEqual(a.caption(at: now), "–")
    }
    func testWhatTookItsPlaceIsNotAsked() throws {
        let f = FileManager.default, root = f.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? f.removeItem(at: root) }
        try f.createDirectory(at: root.appendingPathComponent("bin"), withIntermediateDirectories: true)
        for n in ["cursor-agent-1", "agent-host-2"] { try Data().write(to: root.appendingPathComponent(n)) }
        let link = root.appendingPathComponent("bin/cursor-agent")
        try f.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("cursor-agent-1")); XCTAssertTrue(Tool.isCursor(link.path))
        try f.removeItem(at: link); try f.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("agent-host-2")); XCTAssertFalse(Tool.isCursor(link.path))
    }
    /// Really runs it, in homes with names that could break out of the rules.
    func testWhatIsAskedCannotReachGuardedFolders() throws {
        let f = FileManager.default, root = f.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? f.removeItem(at: root) }
        for name in ["me", "a b (c) [d]*", "q\"uo)te", "back\\slash", "中文"] {
            let home = root.appendingPathComponent(name)
            for d in ["Desktop/skill", "Library/CloudStorage/x", ".cursor", "Desktops", "Dropbox (Me)", "far", "farther", "farthest"] { try f.createDirectory(at: home.appendingPathComponent(d), withIntermediateDirectories: true); try Data("seen".utf8).write(to: home.appendingPathComponent(d + "/note")) }
            try f.createSymbolicLink(at: home.appendingPathComponent(".cursor/skill"), withDestinationURL: home.appendingPathComponent("Desktop/skill"))
            try f.createSymbolicLink(at: home.appendingPathComponent("Google Drive"), withDestinationURL: home.appendingPathComponent("Library/CloudStorage/x")); try f.createSymbolicLink(atPath: home.appendingPathComponent("OneDrive").path, withDestinationPath: "far")
            // /var is itself a link, and so may be what the link leads to
            try f.createSymbolicLink(atPath: home.appendingPathComponent("iCloud").path, withDestinationPath: home.path.replacingOccurrences(of: "/private/var/", with: "/var/") + "/farther")
            try f.createSymbolicLink(atPath: home.appendingPathComponent("step").path, withDestinationPath: "farthest"); try f.createSymbolicLink(atPath: home.appendingPathComponent("dropbox-old").path, withDestinationPath: "step")
            func cat(_ path: String) throws -> String {
                let words = Tool.fenced(home: home.path), p = Process(), out = Pipe()
                p.executableURL = URL(fileURLWithPath: words[0]); p.arguments = words.dropFirst() + ["/bin/cat", home.appendingPathComponent(path).path]; p.currentDirectoryURL = home; p.standardOutput = out; p.standardError = FileHandle.nullDevice
                try p.run(); let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self)
            }
            XCTAssertEqual(try cat(".cursor/note"), "seen", name); XCTAssertEqual(try cat("Desktops/note"), "seen", name)
            for off in ["Desktop/skill/note", ".cursor/skill/note", "Library/CloudStorage/x/note", "Dropbox (Me)/note", "Google Drive/note", "OneDrive/note", "far/note", "iCloud/note", "farther/note", "dropbox-old/note", "farthest/note"] { XCTAssertEqual(try cat(off), "", "\(name): \(off)") }
        }
    }
}
