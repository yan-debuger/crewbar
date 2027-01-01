import XCTest
@testable import CrewbarCore

/// Last look: a feed that already belongs to one app must not hide another, and a name still must not pick an app.
final class RadarFinalTests: XCTestCase {
    func app(_ id: String, name: String, file: String, bundle: String, open: Bool, path: String? = nil) -> Known.App {
        .init(id: id, bundle: bundle, name: name, path: path ?? "/A/\(file).app", open: open)
    }

    var gemini: Known.App { app("gemini", name: "Gemini", file: "Gemini", bundle: "com.google.GeminiMacOS", open: true) }
    var kiro: Known.App { app("kiro", name: "Kiro", file: "Kiro", bundle: "dev.kiro.desktop", open: false) }
    var jan: Known.App { app("jan", name: "Jan", file: "Jan", bundle: "jan.ai.app", open: true) }
    var cursor: Known.App { app("cursor", name: "Grok Build", file: "Grok Build", bundle: "com.todesktop.230313mzl4w4u92", open: true) }
    var qwen: Known.App { app("qwen", name: "千问办公", file: "QwenWorkCN", bundle: "cn.qwenwork.desktop.mac", open: false) }
    var chatgpt: Known.App { app("codex", name: "ChatGPT", file: "ChatGPT", bundle: "com.openai.codex", open: true) }

    func found(_ filled: [Agent], id: String) -> Agent? { filled.first { $0.found && $0.app == Known.apps.first { $0.id == id }?.bundle } }

    /// Signoff test only checks that some line still has id gemini. The feed already has that id, so the real Gemini app can vanish unnoticed.
    func testPathToKiroDoesNotHideTheRealGeminiApp() {
        let filled = Known.fill([Agent(id: "gemini", name: "My Notes", app: "Kiro")], with: [gemini, kiro]) { _ in "/A/Kiro.app" }
        XCTAssertEqual(filled.first { $0.id == "gemini" && !$0.found }?.open, false, "path is Kiro, open must follow Kiro")
        XCTAssertNotNil(found(filled, id: "gemini"), "real Gemini hidden because the feed reused its id: \(filled.map { "\($0.id) name=\($0.name) found=\($0.found) open=\(String(describing: $0.open))" })")
        XCTAssertEqual(found(filled, id: "gemini")?.open, true)
        XCTAssertFalse(filled.contains { $0.id == "kiro" }, "Kiro merged by path")
    }

    /// Filename already tied this feed to Jan. The known id kiro must not swallow the real Kiro line.
    func testFilenameJanDoesNotHideTheRealKiroApp() {
        let filled = Known.fill([Agent(id: "kiro", name: "Kiro", app: "Jan")], with: [jan, kiro]) { _ in nil }
        XCTAssertEqual(filled.first { $0.id == "kiro" && !$0.found }?.open, true, "app Jan should decide open")
        XCTAssertNotNil(found(filled, id: "kiro"), "real Kiro hidden after the feed matched Jan: \(filled.map { "\($0.id) name=\($0.name) found=\($0.found) open=\(String(describing: $0.open))" })")
        XCTAssertEqual(found(filled, id: "kiro")?.open, false)
        XCTAssertFalse(filled.contains { $0.found && $0.id == "jan" }, "Jan merged by filename")
    }

    /// Bundle already tied this feed to Kiro. A Gemini display name and a gemini id must not hide Gemini.
    func testBundleKiroDoesNotHideGeminiWhenTheFeedIdIsGemini() {
        let filled = Known.fill([Agent(id: "gemini", name: "Gemini", app: "dev.kiro.desktop")], with: [gemini, kiro]) { _ in nil }
        XCTAssertEqual(filled.first { $0.id == "gemini" && !$0.found }?.open, false)
        XCTAssertNotNil(found(filled, id: "gemini"), "real Gemini hidden: \(filled.map { "\($0.id) found=\($0.found) open=\(String(describing: $0.open))" })")
    }

    /// Credits stay out of the match loop. A credits feed that reused a known id must not hide that app.
    func testACreditsFeedWithAKnownIdDoesNotHideThatApp() {
        var credits = Agent(id: "kiro", name: "Credits")
        credits.credits = [Credit("gift", "1")]
        let filled = Known.fill([credits], with: [kiro, gemini]) { _ in nil }
        XCTAssertNotNil(found(filled, id: "kiro"), "credits id hid Kiro: \(filled.map { "\($0.id) loose=\($0.loose) found=\($0.found)" })")
        XCTAssertTrue(filled.contains { $0.id == "gemini" && $0.found })
        XCTAssertEqual(filled.last?.id, "kiro", "credits should stay last, but the credits feed itself used id kiro")
    }

    /// Display name of Qwen is 千问办公; the file is QwenWorkCN. app: 千问办公 must not steal Qwen.
    func testAppFieldSetToQwenDisplayNameDoesNotStealQwen() {
        let filled = Known.fill([Agent(id: "notes", name: "Notes", app: "千问办公")], with: [qwen, gemini]) { _ in nil }
        XCTAssertNil(filled.first { $0.id == "notes" }?.open)
        XCTAssertNotNil(found(filled, id: "qwen"), "display name in app field stole Qwen: \(filled.map(\.id))")
    }

    /// This Mac's Codex file is ChatGPT.app. app: ChatGPT is the filename, so that feed is Codex. A different id still merges.
    func testAppFilenameChatGPTIsCodex() {
        let filled = Known.fill([Agent(id: "mine", name: "Mine", app: "ChatGPT")], with: [chatgpt, gemini]) { _ in "/A/ChatGPT.app" }
        XCTAssertEqual(filled.map(\.id), ["mine", "gemini"])
        XCTAssertEqual(filled.first?.open, true)
    }

    /// Cursor's file on this Mac is Grok Build.app. app: Cursor is neither the file nor the bundle, so Cursor stays its own line.
    func testAppFieldCursorDoesNotMatchGrokBuild() {
        let filled = Known.fill([Agent(id: "mine", name: "Mine", app: "Cursor")], with: [cursor, gemini]) { _ in nil }
        XCTAssertNil(filled.first { $0.id == "mine" }?.open, "app Cursor matched Grok Build: \(filled.map { "\($0.id) open=\(String(describing: $0.open))" })")
        XCTAssertNotNil(found(filled, id: "cursor"))
        XCTAssertEqual(found(filled, id: "cursor")?.open, true)
    }

    /// Two known apps, feed matches neither by path, bundle, file or id. Both stay.
    func testANotesFeedWithItsOwnAppLeavesKnownAppsAlone() {
        let filled = Known.fill([Agent(id: "notes", name: "Kiro", app: "Notes")], with: [kiro, gemini]) { _ in "/A/Notes.app" }
        XCTAssertEqual(Set(filled.map(\.id)), Set(["notes", "kiro", "gemini"]))
        XCTAssertNil(filled.first { $0.id == "notes" }?.open)
    }

    /// Same known id, no app: one line, and it hears that the app is open. This is the documented id match.
    func testSameIdWithoutAnAppStillMerges() {
        let filled = Known.fill([Agent(id: "kiro", name: "My Kiro")], with: [kiro]) { _ in nil }
        XCTAssertEqual(filled.map(\.id), ["kiro"])
        XCTAssertEqual(filled.first?.open, false)
        XCTAssertEqual(filled.first?.found, false)
    }

    /// Filename match is case-insensitive, like the bundle. Path is not part of this case.
    func testFilenameMatchIgnoresCase() {
        let filled = Known.fill([Agent(id: "mine", name: "Mine", app: "kiro")], with: [kiro]) { _ in nil }
        XCTAssertEqual(filled.map(\.id), ["mine"])
        XCTAssertEqual(filled.first?.open, false)
    }

    /// Display name of Doubao Work has a space; the file is DoubaoWork. app set to the display name must not steal it.
    func testAppFieldSetToDoubaoDisplayNameDoesNotStealDoubao() {
        let doubao = app("doubao", name: "Doubao Work", file: "DoubaoWork", bundle: "com.work.pc.doubao", open: true)
        let filled = Known.fill([Agent(id: "notes", name: "Notes", app: "Doubao Work")], with: [doubao, gemini]) { _ in nil }
        XCTAssertNil(filled.first { $0.id == "notes" }?.open)
        XCTAssertNotNil(found(filled, id: "doubao"), "display name in app field stole Doubao: \(filled.map(\.id))")
    }

    /// A found app that is closed has nothing to say, so it belongs in the silent row. `speaks` lives on the panel, so the same rule is written out here.
    func testAClosedFoundAppHasNothingToSay() {
        func speaks(_ a: Agent) -> Bool { !a.jobs.isEmpty || !a.credits.isEmpty || a.open == true || a.left != nil && (!a.isStale() || a.left! > 0) }
        var closed = Agent(id: "kiro", name: "Kiro")
        closed.blind = true; closed.found = true; closed.open = false
        XCTAssertFalse(speaks(closed))
        var open = closed; open.open = true
        XCTAssertTrue(speaks(open))
    }
}
