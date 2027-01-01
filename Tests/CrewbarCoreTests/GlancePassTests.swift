import XCTest
@testable import CrewbarCore

/// What the log reader owes the tray.
final class GlancePassTests: XCTestCase {
    var root: URL!
    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: root.appendingPathComponent("-w-app"), withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    var file: String { ClaudeLog.real(root).appendingPathComponent("-w-app/s1.jsonl").path }
    func line(_ kind: String, _ content: Any, id: String = "m1", at: Date = Date()) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var m: [String: Any] = ["content": content, "id": id, "model": "claude-opus-5-6"]
        if kind == "assistant" { m["usage"] = ["output_tokens": 1_000] }
        return String(decoding: try! JSONSerialization.data(withJSONObject: ["type": kind, "timestamp": f.string(from: at), "cwd": "/w/app/sub", "message": m]), as: UTF8.self) + "\n"
    }
    func add(_ s: String) {
        if !FileManager.default.fileExists(atPath: file) { FileManager.default.createFile(atPath: file, contents: nil) }
        let h = FileHandle(forWritingAtPath: file)!; h.seekToEndOfFile(); h.write(Data(s.utf8)); try! h.close()
    }
    /// Compact JSON still has to work. This is the control.
    func testCompactAssistantLineIsRead() {
        add(line("assistant", [["type": "tool_use", "name": "Read", "input": [String: Any]()]]))
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.count, 1)
    }

    /// said() looks for `"type":"user"` with no space. A space after the colon is still one JSON object on one line.
    func testSpaceAfterColonStillCountsAsSpeech() {
        let compact = line("assistant", [["type": "tool_use", "name": "Read", "input": [String: Any]()]])
        let spaced = compact.replacingOccurrences(of: "\":", with: "\": ")
        XCTAssertNotEqual(spaced, compact)
        XCTAssertTrue(spaced.contains("\"type\": \"assistant\""), spaced)
        add(spaced)
        let log = ClaudeLog(root: root); log.start()
        XCTAssertEqual(log.snapshot().jobs.count, 1, "JSON with a space after the colon was dropped")
    }

    /// A file last written yesterday is read from its last 4 MB only. A question asked last night, then buried under a long tail, should still wait.
    func testLastNightsQuestionSurvivesALongTail() {
        let night = Calendar.current.startOfDay(for: Date()) - 600
        add(line("assistant", [["type": "tool_use", "name": "AskUserQuestion", "input": [String: Any]()]], at: night))
        let pad = line("progress", String(repeating: "x", count: 200_000), at: night + 1)
        add(String(repeating: pad, count: 25))
        try! FileManager.default.setAttributes([.modificationDate: night + 2], ofItemAtPath: file)
        let size = (try! FileManager.default.attributesOfItem(atPath: file)[.size] as? NSNumber)?.intValue ?? 0
        XCTAssertGreaterThan(size, 1 << 22, "the tail has to be longer than the 4 MB shortcut")
        let log = ClaudeLog(root: root) { night + 3600 }
        log.start()
        XCTAssertEqual(log.snapshot().jobs.first?.state, .asking, "the question sat more than 4 MB from the end of a file untouched today")
    }
}
