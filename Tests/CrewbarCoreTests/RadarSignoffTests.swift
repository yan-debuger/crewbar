import XCTest
@testable import CrewbarCore

/// Tries to make Known.fill treat one app as another.
final class RadarSignoffTests: XCTestCase {
    func app(_ id: String, name: String, file: String, bundle: String, open: Bool, path: String? = nil) -> Known.App {
        .init(id: id, bundle: bundle, name: name, path: path ?? "/A/\(file).app", open: open)
    }

    var cursor: Known.App { app("cursor", name: "Grok Build", file: "Grok Build", bundle: "com.todesktop.230313mzl4w4u92", open: true) }
    var kiro: Known.App { app("kiro", name: "Kiro", file: "Kiro", bundle: "dev.kiro.desktop", open: false) }
    var jan: Known.App { app("jan", name: "Jan", file: "Jan", bundle: "jan.ai.app", open: true) }
    var gemini: Known.App { app("gemini", name: "Gemini", file: "Gemini", bundle: "com.google.GeminiMacOS", open: true) }
    var doubao: Known.App { app("doubao", name: "DoubaoWork", file: "DoubaoWork", bundle: "com.work.pc.doubao", open: true) }
    var doubaoChat: Known.App { app("doubao-chat", name: "豆包", file: "Doubao", bundle: "com.bot.pc.doubao", open: false) }

    /// A notes feed that happens to be named Jan must not swallow the Jan app.
    func testAFeedNamedJanDoesNotStealTheJanApp() {
        let filled = Known.fill([Agent(id: "notes", name: "Jan")], with: [jan, kiro]) { _ in nil }
        XCTAssertEqual(filled.map(\.id), ["notes", "jan", "kiro"], "name Jan stole Jan: \(filled.map { "\($0.id) open=\(String(describing: $0.open))" })")
        XCTAssertNil(filled.first { $0.id == "notes" }?.open)
        XCTAssertEqual(filled.first { $0.id == "jan" }?.open, true)
    }

    /// The feed already named a different app. Name must not override that and hide Jan.
    func testAFeedNamedJanThatPointsAtNotesDoesNotStealJan() {
        let filled = Known.fill([Agent(id: "notes", name: "Jan", app: "Notes")], with: [jan, kiro]) { _ in "/A/Notes.app" }
        XCTAssertTrue(filled.contains { $0.id == "jan" }, "Notes feed named Jan stole Jan: \(filled.map { "\($0.id) open=\(String(describing: $0.open))" })")
        XCTAssertNil(filled.first { $0.id == "notes" }?.open)
        XCTAssertEqual(filled.first { $0.id == "jan" }?.open, true)
    }

    /// Same shape as the last round's no-duplicate test, but the names belong to two different apps.
    func testAFeedNamedGeminiWithItsOwnAppDoesNotTakeGemini() {
        let filled = Known.fill([Agent(id: "mine", name: "Gemini", app: "Kiro")], with: [gemini, kiro]) { _ in "/A/Kiro.app" }
        XCTAssertEqual(filled.first { $0.id == "mine" }?.open, false, "path is Kiro, so open must follow Kiro, not Gemini")
        XCTAssertTrue(filled.contains { $0.id == "gemini" }, "Gemini vanished: \(filled.map(\.id))")
        XCTAssertFalse(filled.contains { $0.id == "kiro" }, "Kiro should merge into the feed that named Kiro.app")
    }

    /// Path of Kiro, id of Gemini: path is tried first, so this feed is Kiro. Gemini must still show up.
    func testPathBeatsAMismatchedKnownIdAndLeavesTheOtherApp() {
        let filled = Known.fill([Agent(id: "gemini", name: "Gemini", app: "Kiro")], with: [gemini, kiro]) { _ in "/A/Kiro.app" }
        XCTAssertEqual(filled.first { $0.id == "gemini" }?.open, false)
        XCTAssertTrue(filled.contains { $0.id == "gemini" })
        XCTAssertFalse(filled.contains { $0.id == "kiro" }, "Kiro merged by path")
        XCTAssertEqual(filled.filter { $0.id == "gemini" }.count, 1)
    }

    /// Feed id is kiro, app filename is Jan. Filename is tried before id.
    func testAppFilenameBeatsAMismatchedKnownId() {
        let filled = Known.fill([Agent(id: "kiro", name: "Kiro", app: "Jan")], with: [jan, kiro]) { _ in nil }
        XCTAssertEqual(filled.first { $0.id == "kiro" }?.open, true, "app Jan should decide open, not id kiro")
        XCTAssertTrue(filled.contains { $0.id == "kiro" })
    }

    /// Two known Doubao apps: a feed for one must not pick the other by a shared word.
    func testDoubaoAndDoubaoChatStayTwoApps() {
        let filled = Known.fill(
            [Agent(id: "doubao", name: "豆包", app: "DoubaoWork")],
            with: [doubao, doubaoChat]
        ) { _ in "/A/DoubaoWork.app" }
        XCTAssertEqual(filled.first { $0.id == "doubao" }?.open, true)
        XCTAssertTrue(filled.contains { $0.id == "doubao-chat" }, "chat app missing: \(filled.map(\.id))")
        XCTAssertEqual(filled.first { $0.id == "doubao-chat" }?.open, false)
    }

    /// Cursor on this Mac is Grok Build.app. A feed named Cursor with that app must stay Cursor, and Gemini stays Gemini.
    func testCursorNamedFeedDoesNotTakeGemini() {
        let filled = Known.fill(
            [Agent(id: "cursor", name: "Cursor", app: "Grok Build")],
            with: [cursor, gemini]
        ) { _ in "/A/Grok Build.app" }
        XCTAssertEqual(filled.map(\.id), ["cursor", "gemini"])
        XCTAssertEqual(filled.map(\.open), [true, true])
    }

    /// Unrelated feed, different name, no app: known apps stay on their own lines.
    func testAnUnrelatedFeedLeavesKnownAppsAlone() {
        let filled = Known.fill([Agent(id: "notes", name: "Paper Garden")], with: [cursor, gemini, kiro]) { _ in nil }
        XCTAssertEqual(Set(filled.map(\.id)), Set(["notes", "cursor", "gemini", "kiro"]))
        XCTAssertNil(filled.first { $0.id == "notes" }?.open)
    }

    /// Id match is exact. "Kiro" is not "kiro", so a differently named feed with that id must not hide the real Kiro line unless another way matches.
    func testKnownIdIsCaseSensitive() {
        let filled = Known.fill([Agent(id: "Kiro", name: "Notes")], with: [kiro]) { _ in nil }
        XCTAssertTrue(filled.contains { $0.id == "kiro" }, "case-different id hid Kiro: \(filled.map(\.id))")
        XCTAssertNil(filled.first { $0.id == "Kiro" }?.open)
    }

    /// Two feeds named Kiro must not hide the real Kiro line, and must not both wear Kiro's open flag.
    func testTwoFeedsNamedKiroDoNotHideKiro() {
        let filled = Known.fill(
            [Agent(id: "one", name: "Kiro"), Agent(id: "two", name: "Kiro")],
            with: [kiro]
        ) { _ in nil }
        XCTAssertTrue(filled.contains { $0.id == "kiro" }, "two namesakes hid Kiro: \(filled.map { "\($0.id) open=\(String(describing: $0.open))" })")
        XCTAssertNil(filled.first { $0.id == "one" }?.open)
        XCTAssertNil(filled.first { $0.id == "two" }?.open)
    }

    /// Bundle id on the feed must beat a display name that belongs to someone else.
    func testBundleBeatsAWrongDisplayName() {
        let filled = Known.fill(
            [Agent(id: "mine", name: "Gemini", app: "dev.kiro.desktop")],
            with: [gemini, kiro]
        ) { _ in nil }
        XCTAssertEqual(filled.first { $0.id == "mine" }?.open, false, "bundle is Kiro, open must follow Kiro")
        XCTAssertTrue(filled.contains { $0.id == "gemini" }, "Gemini hidden by the feed name: \(filled.map(\.id))")
    }

    /// This Mac: Codex lives in ChatGPT.app, display name ChatGPT. A feed named ChatGPT must not become Codex.
    func testAFeedNamedChatGPTDoesNotBecomeCodex() {
        let chatgpt = app("codex", name: "ChatGPT", file: "ChatGPT", bundle: "com.openai.codex", open: true)
        let filled = Known.fill([Agent(id: "notes", name: "ChatGPT")], with: [chatgpt, gemini]) { _ in nil }
        XCTAssertTrue(filled.contains { $0.id == "codex" }, "ChatGPT name stole Codex: \(filled.map { "\($0.id) open=\(String(describing: $0.open))" })")
        XCTAssertNil(filled.first { $0.id == "notes" }?.open)
        XCTAssertEqual(filled.first { $0.id == "codex" }?.open, true)
    }

    /// This Mac: Qwen's display name is 千问办公. A feed with that name and another id must not hide Qwen.
    func testAFeedNamedQwenOfficeDoesNotHideQwen() {
        let qwen = app("qwen", name: "千问办公", file: "QwenWorkCN", bundle: "cn.qwenwork.desktop.mac", open: false)
        let filled = Known.fill([Agent(id: "notes", name: "千问办公")], with: [qwen, gemini]) { _ in nil }
        XCTAssertTrue(filled.contains { $0.id == "qwen" }, "千问办公 name stole Qwen: \(filled.map(\.id))")
        XCTAssertNil(filled.first { $0.id == "notes" }?.open)
    }
}
