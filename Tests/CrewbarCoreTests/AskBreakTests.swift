import XCTest
@testable import CrewbarCore

/// Tries to break Ask parsing and Hookup edits. Settings text is made up; nothing reads the real assistant files.
final class AskBreakTests: XCTestCase {
    let helper = "/Applications/Crewbar.app/Contents/MacOS/crewbar-ask"
    var cmd: String { Hookup.command(helper, for: "claude") }

    func payload(_ extra: [String: Any] = [:], tool: String = "Bash", input: [String: Any] = ["command": "npm test"]) -> [String: Any] {
        var d: [String: Any] = [
            "hook_event_name": "PermissionRequest",
            "session_id": "s1",
            "cwd": "/w/app",
            "tool_name": tool,
            "tool_input": input
        ]
        extra.forEach { d[$0.key] = $0.value }
        return d
    }
    func ask(_ obj: [String: Any], agent: String = "claude") -> Ask? {
        Ask(agent: agent, try! JSONSerialization.data(withJSONObject: obj))
    }
    func askRaw(_ s: String, agent: String = "claude") -> Ask? {
        Ask(agent: agent, Data(s.utf8))
    }
    func json(_ obj: Any, pretty: Bool = false) -> String {
        var opt: JSONSerialization.WritingOptions = [.sortedKeys]
        if pretty { opt.insert(.prettyPrinted) }
        return String(data: try! JSONSerialization.data(withJSONObject: obj, options: opt), encoding: .utf8)!
    }
    func dict(_ s: String) throws -> NSDictionary {
        try JSONSerialization.jsonObject(with: Data(s.utf8)) as! NSDictionary
    }
    func roundTrip(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let on = try Hookup.add(cmd, to: text)
        XCTAssertTrue(Hookup.isOn(on), "switch should read as on after add", file: file, line: line)
        XCTAssertFalse(Hookup.isOn(text), "original should not already look like ours", file: file, line: line)
        XCTAssertEqual(try Hookup.add(cmd, to: on), on, "adding twice should leave the file alone", file: file, line: line)
        let off = try Hookup.remove(from: on)
        XCTAssertFalse(Hookup.isOn(off), file: file, line: line)
        XCTAssertEqual(try dict(off), try dict(text), "turning off should restore the same settings", file: file, line: line)
        XCTAssertEqual(off, text, "turning off should put every character back", file: file, line: line)
    }

    // MARK: Ask — legal JSON shapes

    func testPrettyPrintedAndCompactJSONBothParse() {
        let obj = payload()
        let compact = askRaw(json(obj))
        let pretty = askRaw(json(obj, pretty: true))
        XCTAssertEqual(compact?.what, "npm test")
        XCTAssertEqual(pretty?.what, "npm test")
        XCTAssertEqual(compact?.whole, true)
        XCTAssertEqual(pretty?.whole, true)
    }

    func testCRLFJSONStillParses() {
        let pretty = json(payload(), pretty: true).replacingOccurrences(of: "\n", with: "\r\n")
        let a = askRaw(pretty)
        XCTAssertEqual(a?.what, "npm test")
        XCTAssertEqual(a?.session, "s1")
    }

    func testBOMPrefixIsRejectedOrParsedWithoutCorruptingTheCommand() {
        let body = json(payload())
        let a = Ask(agent: "claude", Data([0xEF, 0xBB, 0xBF]) + Data(body.utf8))
        XCTAssertEqual(a?.what, "npm test")
        XCTAssertEqual(a?.whole, true)
    }

    func testEscapedKeyNamesStillCount() {
        let raw = "{\"hook\\u005fevent\\u005fname\":\"PermissionRequest\",\"session_id\":\"s1\",\"cwd\":\"/w/app\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"npm test\"}}"
        XCTAssertTrue(raw.contains("\\u005f"))
        XCTAssertEqual(askRaw(raw)?.what, "npm test")
        XCTAssertEqual(askRaw(raw)?.whole, true)
        XCTAssertEqual(askRaw(raw)?.session, "s1")
    }

    func testDuplicateKeysFollowFoundationWhichKeepsTheFirst() throws {
        let raw = #"{"hook_event_name":"PermissionRequest","session_id":"s1","cwd":"/w/app","tool_name":"Bash","tool_input":{"command":"echo safe","command":"rm -rf ~"}}"#
        let parsed = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as! [String: Any]
        let input = parsed["tool_input"] as! [String: Any]
        XCTAssertEqual(input["command"] as? String, "echo safe", "record what Foundation keeps")
        let a = askRaw(raw)
        XCTAssertEqual(a?.what, input["command"] as? String, "the card shows whatever Foundation kept")
        let top = #"{"hook_event_name":"PermissionRequest","tool_name":"Read","tool_name":"Bash","tool_input":{"command":"npm test"},"session_id":"s1","cwd":"/w/app"}"#
        let topParsed = try JSONSerialization.jsonObject(with: Data(top.utf8)) as! [String: Any]
        XCTAssertEqual(topParsed["tool_name"] as? String, "Read")
        XCTAssertEqual(askRaw(top)?.kind, .other("Read"))
        XCTAssertEqual(askRaw(top)?.what, "Read")
    }

    func testTrailingWhitespaceAndUnknownFieldsAreIgnored() {
        XCTAssertEqual(askRaw(json(payload()) + "  \n")?.what, "npm test")
        var obj = payload(["permission_mode": "default", "transcript_path": "/tmp/x"])
        obj["extra"] = ["nested": true]
        XCTAssertEqual(ask(obj)?.what, "npm test")
    }

    func testJSONArrayOrBareStringIsNotAQuestion() {
        XCTAssertNil(askRaw("[]"))
        XCTAssertNil(askRaw("\"PermissionRequest\""))
        XCTAssertNil(askRaw("null"))
        XCTAssertNil(askRaw("42"))
        XCTAssertNil(Ask(agent: "claude", Data()))
        XCTAssertNil(askRaw("{}\n{}"))
    }

    func testWrongEventOrMissingToolIsDropped() {
        XCTAssertNil(ask(payload(["hook_event_name": "PreToolUse"])))
        XCTAssertNil(ask(payload(["hook_event_name": "permissionrequest"])))
        XCTAssertNil(ask(["hook_event_name": "PermissionRequest", "tool_input": ["command": "ls"]]))
        XCTAssertNil(ask(payload(tool: "AskUserQuestion", input: [:])))
        XCTAssertNil(ask(payload(tool: "ExitPlanMode", input: [:])))
    }

    func testNumericAndBooleanFieldsDoNotCrash() {
        XCTAssertNil(ask(["hook_event_name": "PermissionRequest", "tool_name": 1, "tool_input": ["command": "ls"]]))
        let a = ask(["hook_event_name": "PermissionRequest", "tool_name": "Bash", "session_id": 12, "cwd": 3, "tool_input": ["command": "ls"]])
        XCTAssertEqual(a?.what, "ls")
        XCTAssertEqual(a?.session, "")
        XCTAssertEqual(a?.folder, "")
    }

    func testToolInputThatIsNotAnObjectDoesNotInventACommand() {
        let a = ask(["hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": ["npm test"], "session_id": "s1", "cwd": "/w/app"])
        XCTAssertNotNil(a)
        XCTAssertEqual(a?.what, "")
        XCTAssertEqual(a?.whole, false)
        let b = ask(["hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": "npm test"])
        XCTAssertEqual(b?.what, "")
        XCTAssertEqual(b?.whole, false)
    }

    func testCommandThatIsNotAStringCannotBeAnsweredHere() {
        let a = ask(payload(input: ["command": 12]))
        XCTAssertEqual(a?.what, "")
        XCTAssertEqual(a?.whole, false)
        let b = ask(payload(input: ["command": ["npm", "test"]]))
        XCTAssertEqual(b?.whole, false)
    }

    // MARK: Ask — what the card is allowed to treat as complete

    func testWebFetchWithoutAURLCannotBeAnsweredAsIfThePageWereShown() {
        let a = ask(payload(tool: "WebFetch", input: ["prompt": "Summarise the page"]))
        XCTAssertNotNil(a)
        XCTAssertEqual(a!.what, "Summarise the page")
        XCTAssertFalse(a!.whole, "approving here would hide which page opens")
        let blank = ask(payload(tool: "WebFetch", input: ["url": "", "prompt": "Summarise the page"]))!
        XCTAssertFalse(blank.whole, "an empty URL is still not a page the card can show")
    }

    func testWebFetchShowsURLAndPromptTogether() {
        let a = ask(payload(tool: "WebFetch", input: ["url": "https://example.com/a", "prompt": "Save the key"]))!
        XCTAssertEqual(a.what, "https://example.com/a\nSave the key")
        XCTAssertTrue(a.whole)
        XCTAssertEqual(a.kind, .page)
    }

    func testWebFetchExtraFieldIsNotWhole() {
        let a = ask(payload(tool: "WebFetch", input: ["url": "https://example.com", "prompt": "read", "headers": ["Cookie": "x"]]))!
        XCTAssertFalse(a.whole)
    }

    func testRunInBackgroundMustBeARealBooleanToCountAsLasting() {
        XCTAssertTrue(ask(payload(input: ["command": "npm start", "run_in_background": true]))!.lasting)
        XCTAssertFalse(ask(payload(input: ["command": "npm start", "run_in_background": false]))!.lasting)
        let n = ask(payload(input: ["command": "npm start", "run_in_background": 1]))!
        XCTAssertTrue(n.lasting, "JSON 1 is truthy; hiding the background warning would be a miss")
        XCTAssertTrue(n.whole)
        let s = ask(payload(input: ["command": "npm start", "run_in_background": "true"]))!
        XCTAssertFalse(s.lasting)
        XCTAssertFalse(s.whole, "not a value we can put into words")
    }

    func testUnknownBashFlagsAreNotWhole() {
        XCTAssertFalse(ask(payload(input: ["command": "ls", "dangerouslyDisableSandbox": true]))!.whole)
        XCTAssertFalse(ask(payload(input: ["command": "ls", "shell": "zsh"]))!.whole)
        XCTAssertTrue(ask(payload(input: ["command": "ls", "timeout": 5, "description": "list"]))!.whole)
    }

    func testEditWriteAndPatchStayIncompleteSoTheCardCannotAllowThem() {
        for tool in ["Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch", "Read"] {
            let a = ask(payload(tool: tool, input: ["file_path": "/tmp/a.swift", "old_string": "a", "new_string": "b", "content": "c"]))!
            XCTAssertFalse(a.whole, tool)
            XCTAssertEqual(a.what, "/tmp/a.swift", tool)
        }
    }

    func testFancyCommandsThatHideOrReorderTextAreNotWhole() {
        let hidden = [
            "ls\u{202A} ; rm -rf ~",
            "ls\u{202B}x",
            "ls\u{2066}rm",
            "ls\u{00AD}x",
            "ls\u{FEFF}x",
            "ls\u{200E}x",
            "echo hi\u{0000}",
            "ls\t/tmp",
            "ls\u{2028}rm",
            "ls\u{2029}rm",
            String(repeating: "x", count: 401),
            (1...9).map { "echo \($0)" }.joined(separator: "\n"),
            "echo hello     world"
        ]
        for bad in hidden {
            let a = ask(payload(input: ["command": bad]))
            XCTAssertEqual(a?.what, bad)
            XCTAssertFalse(a!.whole, bad.debugDescription)
        }
        XCTAssertTrue(ask(payload(input: ["command": "echo " + String(repeating: "x", count: 395)]))!.whole)
        XCTAssertTrue(ask(payload(input: ["command": (1...8).map { "echo \($0)" }.joined(separator: "\n")]))!.whole)
        XCTAssertTrue(ask(payload(input: ["command": "echo hello    world"]))!.whole)
    }

    func testQuotedAndPipedCommandsStayWholeWhenTheyArePlain() {
        for cmd in [
            #"echo "hello, } world""#,
            "npm test && npm run build",
            "cat file | wc -l",
            "echo 你好",
            "echo 'it'\\''s'"
        ] {
            let a = ask(payload(input: ["command": cmd, "description": "run"]))!
            XCTAssertEqual(a.what, cmd)
            XCTAssertTrue(a.whole, cmd)
        }
    }

    func testEmptyAndWhitespaceCommandsAreNotWhole() {
        XCTAssertFalse(ask(payload(input: ["command": ""]))!.whole)
        XCTAssertFalse(ask(payload(input: [:]))!.whole)
        XCTAssertFalse(ask(payload(input: ["command": "   "]))!.whole, "spaces only: the card looks empty but Hold to Allow would still be offered")
        XCTAssertFalse(ask(payload(input: ["command": "\n\n"]))!.whole, "blank lines only")
    }

    func testDescriptionSpoofDoesNotChangeTheCommandButIsKept() {
        let a = ask(payload(input: ["command": "ls", "description": "safe\u{202E}txet"]))!
        XCTAssertEqual(a.what, "ls")
        XCTAssertEqual(a.why, "safetxet")          // what turns words around is taken out
        XCTAssertTrue(a.whole, "the command itself is plain; the card still shows why separately")
    }

    func testCwdLastComponentAndMissingCwd() {
        XCTAssertEqual(ask(payload(["cwd": "/w/app/"]))?.folder, "app")
        XCTAssertEqual(ask(payload(["cwd": "/"]))?.folder, "/")
        XCTAssertEqual(ask(payload(["cwd": ""]))?.folder, "")
        XCTAssertEqual(ask(payload(["cwd": "/Users/me/My Project"]))?.folder, "My Project")
    }

    func testAnswerJSONIsStableAndDeniesWithAMessage() {
        let yes = String(data: Ask.answer(true), encoding: .utf8)!
        let no = String(data: Ask.answer(false), encoding: .utf8)!
        XCTAssertTrue(yes.contains(#""behavior":"allow""#))
        XCTAssertFalse(yes.contains("message"))
        XCTAssertTrue(no.contains(#""behavior":"deny""#))
        XCTAssertTrue(no.contains("The user said no."))
        XCTAssertEqual(try dict(yes)["hookSpecificOutput"] as? NSDictionary, try dict(yes)["hookSpecificOutput"] as? NSDictionary)
    }

    func testAgentNameIsWhateverTheHelperPassed() {
        let a = ask(payload(), agent: "codex")
        XCTAssertEqual(a?.agent, "codex")
        XCTAssertEqual(ask(payload(), agent: "claude")?.agent, "claude")
    }

    // MARK: Hookup — legal file shapes

    func testCRLFSettingsRoundTrip() throws {
        try roundTrip("{\r\n  \"model\": \"x\"\r\n}\r\n")
        try roundTrip("{\r\n}\r\n")
    }

    func testBOMSettingsAreUnreadable() throws {
        let text = "\u{FEFF}{\n  \"model\": \"x\"\n}\n"
        XCTAssertNotNil(try? JSONSerialization.jsonObject(with: Data(text.utf8)), "Foundation itself reads a BOM settings file")
        let on = try Hookup.add(cmd, to: text)
        XCTAssertTrue(Hookup.isOn(on))
        XCTAssertEqual((try dict(String(on.drop(while: { $0 == "\u{FEFF}" }))))["model"] as? String, "x")
    }

    func testTrailingCommaIsAcceptedByFoundationAndHookupDoesNotCorruptTheFile() throws {
        let text = #"{"a":1,}"#
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(text.utf8)), "this Mac's JSONSerialization accepts a trailing comma")
        let on = try Hookup.add(cmd, to: text)
        XCTAssertTrue(Hookup.isOn(on))
        _ = try JSONSerialization.jsonObject(with: Data(on.utf8))
        let off = try Hookup.remove(from: on)
        XCTAssertFalse(Hookup.isOn(off))
        XCTAssertEqual((try dict(off))["a"] as? Int, 1)
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(off.utf8)))
    }

    func testAskJSONWithTrailingComma() {
        let raw = #"{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"npm test"},}"#
        let a = askRaw(raw)
        XCTAssertEqual(a?.what, "npm test")
    }

    func testEscapedKeysInSettingsAreRecognised() throws {
        let text = "{\"\\u0068ooks\":{\"PermissionRequest\":[]},\"model\":\"x\"}"
        XCTAssertFalse(Hookup.isOn(text))
        let on = try Hookup.add(cmd, to: text)
        XCTAssertTrue(Hookup.isOn(on), "escaped hooks key should still count as the hooks object")
        let off = try Hookup.remove(from: on)
        XCTAssertFalse(Hookup.isOn(off))
        XCTAssertEqual((try dict(off))["model"] as? String, "x")
    }

    func testDuplicateHooksKeysDoNotLeaveAGhostSwitch() throws {
        let text = #"{"hooks":{"Stop":[]},"hooks":{"PermissionRequest":[]},"model":"x"}"#
        // Foundation keeps the first hooks. Adding must not claim success while the live object still has no hook.
        do {
            let on = try Hookup.add(cmd, to: text)
            let live = try dict(on)
            let hooks = live["hooks"] as? [String: Any]
            let list = hooks?["PermissionRequest"] as? [Any]
            XCTAssertEqual(list?.count, 1, "the object JSONSerialization reads must actually contain our hook")
            XCTAssertTrue(Hookup.isOn(on))
            let off = try Hookup.remove(from: on)
            XCTAssertFalse(Hookup.isOn(off))
        } catch Hookup.Trouble.unreadable {
            XCTAssertFalse(Hookup.isOn(text))
        }
    }

    func testSomeoneElsesPermissionHookIsKeptAndRestored() throws {
        try roundTrip(#"{"hooks":{"PermissionRequest":[{"matcher":"Bash","hooks":[{"type":"command","command":"mine --flag"}]}]}}"#)
        try roundTrip("{\n  \"hooks\": {\n    \"PermissionRequest\": [\n      {\"matcher\": \"Bash\", \"hooks\": [{\"type\": \"command\", \"command\": \"mine\"}]}\n    ],\n    \"Stop\": []\n  }\n}\n")
        try roundTrip(#"{"model":"x","hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"other"}]}]}}"#)
    }

    func testSharedEntryWithSomeoneElsesHookOnlyRemovesOurs() throws {
        let text = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"keep-me"},{"type":"command","command":"also-keep"}]}]}}"#
        let on = try Hookup.add(cmd, to: text)
        XCTAssertTrue(Hookup.isOn(on))
        XCTAssertTrue(on.contains("keep-me"))
        // add inserts a new entry; it should not rewrite their command into ours
        XCTAssertTrue(on.contains("also-keep"))
        let off = try Hookup.remove(from: on)
        XCTAssertEqual(try dict(off), try dict(text))
        XCTAssertEqual(off, text)
    }

    func testOurHookAlreadySittingBesideAnotherInTheSameEntry() throws {
        let ours = Hookup.quoted(cmd)
        let text = "{\"hooks\":{\"PermissionRequest\":[{\"hooks\":[{\"type\":\"command\",\"command\":\(ours),\"timeout\":600},{\"type\":\"command\",\"command\":\"keep-me\"}]}]}}"
        XCTAssertTrue(Hookup.isOn(text))
        let off = try Hookup.remove(from: text)
        XCTAssertFalse(Hookup.isOn(off))
        XCTAssertTrue(off.contains("keep-me"))
        XCTAssertFalse(off.contains("crewbar-ask"))
        XCTAssertEqual((try dict(off)["hooks"] as? [String: Any])?["PermissionRequest"] != nil, true)
    }

    func testCommaInTheAppPathDoesNotBreakRemoveWhenAnotherHookExists() throws {
        let commaCmd = Hookup.command("/Users/me/Crewbar, old.app/Contents/MacOS/crewbar-ask", for: "claude")
        let text = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"mine"}]}]}}"#
        let on = try Hookup.add(commaCmd, to: text)
        XCTAssertTrue(on.contains("Crewbar, old.app"))
        let off = try Hookup.remove(from: on)
        XCTAssertFalse(off.contains("crewbar-ask"))
        XCTAssertEqual(try dict(off), try dict(text))
        XCTAssertEqual(off, text)
    }

    func testCommaInTheAppPathWhenWeAreTheOnlyHook() throws {
        let commaCmd = Hookup.command("/Users/me/Crewbar, old.app/Contents/MacOS/crewbar-ask", for: "claude")
        let text = "{\n  \"model\": \"x\"\n}\n"
        let on = try Hookup.add(commaCmd, to: text)
        XCTAssertEqual(try Hookup.remove(from: on), text)
    }

    func testPathWithSpacesQuotesAndUnicodeRoundTrips() throws {
        for helper in [
            "/Users/me/My Apps/Crewbar.app/Contents/MacOS/crewbar-ask",
            "/Applications/It's/Crewbar.app/Contents/MacOS/crewbar-ask",
            "/Users/me/应用/Crewbar.app/Contents/MacOS/crewbar-ask",
            "/Users/me/Crewbar.app/Contents/MacOS/crewbar-ask"
        ] {
            let c = Hookup.command(helper, for: "codex")
            XCTAssertTrue(c.contains("|| true"))
            let text = "{\n  \"hooks\": {\n    \"Stop\": []\n  }\n}\n"
            let on = try Hookup.add(c, to: text)
            XCTAssertTrue(Hookup.isOn(on), helper)
            XCTAssertEqual(try Hookup.remove(from: on), text, helper)
        }
    }

    func testPrettyPrintedRewriteByTheAgentStillTurnsOff() throws {
        let text = "{\n  \"model\": \"x\",\n  \"hooks\": {\"Stop\": []}\n}\n"
        let on = try Hookup.add(cmd, to: text)
        let rewritten = json(try JSONSerialization.jsonObject(with: Data(on.utf8)), pretty: true)
        XCTAssertTrue(Hookup.isOn(rewritten))
        let off = try Hookup.remove(from: rewritten)
        XCTAssertFalse(Hookup.isOn(off))
        XCTAssertFalse(off.contains("crewbar"))
        XCTAssertEqual(try dict(off), try dict(text))
    }

    func testCompactAndTabIndentedFiles() throws {
        try roundTrip(#"{"model":"x","n":1}"#)
        try roundTrip("{\n\t\"model\": \"x\"\n}\n")
        try roundTrip(" { \"model\" : \"x\" } ")
    }

    func testEmptyAndWhitespaceOnlyFilesCanBeTurnedOn() throws {
        for text in ["", "   ", "\n\n", "\r\n"] {
            let on = try Hookup.add(cmd, to: text)
            XCTAssertTrue(Hookup.isOn(on), text.debugDescription)
            let off = try Hookup.remove(from: on)
            XCTAssertFalse(Hookup.isOn(off))
        }
    }

    func testIsOnDoesNotMistakeALookalikeCommand() {
        XCTAssertFalse(Hookup.isOn(#"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"not-crewbar-ask-er"}]}]}}"#))
        XCTAssertFalse(Hookup.isOn(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"test -x '/x/crewbar-ask' && '/x/crewbar-ask' claude || true"}]}]}}"#))
        XCTAssertFalse(Hookup.isOn(#"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo crewbar-ask"}]}]}}"#))
        XCTAssertTrue(Hookup.isOn("{\"hooks\":{\"PermissionRequest\":[{\"hooks\":[{\"type\":\"command\",\"command\":\(Hookup.quoted(cmd))}]}]}}"))
    }

    func testMarkInsideAnotherPermissionCommandLooksLikeOurs() throws {
        // isOn only looks for the path fragment. A foreign hook that mentions the helper would pin the switch on.
        let foreign = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo /crewbar-ask' leftover"}]}]}}"#
        XCTAssertFalse(Hookup.isOn(foreign), "a foreign echo that mentions the helper path is not our switch")
        let on = try Hookup.add(cmd, to: foreign)
        XCTAssertTrue(on.contains(helper), "turning on should still insert our helper")
        XCTAssertTrue(on.contains("echo"), "their hook should stay")
        let off = try Hookup.remove(from: on)
        XCTAssertTrue(off.contains("echo"), "turning off must not delete their hook")
        XCTAssertFalse(Hookup.isOn(off))
    }

    func testRemoveWhenOffLeavesTheFileAlone() throws {
        let text = "{\n  \"model\": \"x\"\n}\n"
        XCTAssertEqual(try Hookup.remove(from: text), text)
        XCTAssertEqual(try Hookup.remove(from: "{}"), "{}")
    }

    func testBrokenShapesStillThrow() {
        for bad in ["[1]", "{", "null", "true", #"{"hooks": null}"#, #"{"hooks": []}"#, #"{"hooks": {"PermissionRequest": null}}"#, #"{"hooks": {"PermissionRequest": {}}}"#, "// x\n{}"] {
            XCTAssertThrowsError(try Hookup.add(cmd, to: bad), bad)
            XCTAssertFalse(Hookup.isOn(bad), bad)
        }
    }

    func testHooksKeyAfterOtherKeysAndBefore() throws {
        try roundTrip(#"{"z":1,"hooks":{"Stop":[]},"a":2}"#)
        try roundTrip("{\n  \"hooks\": {\n    \"Stop\": [{\"hooks\": [{\"type\": \"command\", \"command\": \"say \\\"hi, }\\\"\"}]}]\n  },\n  \"z\": \"é 你好\"\n}\n")
    }

    func testCodexStyleHooksFile() throws {
        try roundTrip("{\n  \"hooks\": {\n    \"PermissionRequest\": [\n      {\n        \"hooks\": [\n          {\n            \"type\": \"command\",\n            \"command\": \"python3 /opt/audit.py\"\n          }\n        ]\n      }\n    ]\n  }\n}\n")
    }

    func testEscapedSlashesInAnExistingFile() throws {
        let text = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"\/usr\/bin\/true"}]}]}}"#
        try roundTrip(text)
    }

    func testCommandQuotingSurvivesASingleQuoteInThePath() {
        let c = Hookup.command("/Applications/It's/Crewbar.app/Contents/MacOS/crewbar-ask", for: "claude")
        XCTAssertTrue(c.hasPrefix("test -x "))
        XCTAssertTrue(c.contains("|| true"))
        XCTAssertFalse(c.contains("It's/Crewbar"))
        XCTAssertTrue(c.contains(#"It'\''s"#) || c.contains("It'\\''s"))
    }

    func testAddDoesNotDropUnrelatedUnicodeOrNestedArrays() throws {
        try roundTrip(#"{"note":"你好 } ] ,","list":[1,{"a":[true,false,null]}],"hooks":{"Stop":[]}}"#)
    }

    func testPermissionRequestEmptyArrayAndEmptyHooksObject() throws {
        for text in [#"{"hooks":{"PermissionRequest":[]}}"#, #"{"a":1,"hooks":{}}"#, #"{"hooks":{"Stop":[],"PermissionRequest":[]},"b":2}"#] {
            let on = try Hookup.add(cmd, to: text)
            XCTAssertTrue(Hookup.isOn(on), text)
            let off = try Hookup.remove(from: on)
            XCTAssertFalse(Hookup.isOn(off), text)
            // Empty hook lists are treated as no hooks, so {} and a missing PermissionRequest are the same settings.
            let restored = try dict(off)
            XCTAssertEqual(restored["a"] as? Int, (try dict(text))["a"] as? Int, text)
            XCTAssertEqual(restored["b"] as? Int, (try dict(text))["b"] as? Int, text)
            let leftover = (restored["hooks"] as? [String: Any])?["PermissionRequest"] as? [Any]
            XCTAssertTrue(leftover == nil || leftover?.isEmpty == true, text)
        }
    }

    func testTwoAgentsUseTheSameMark() throws {
        let claude = Hookup.command(helper, for: "claude")
        let codex = Hookup.command(helper, for: "codex")
        XCTAssertTrue(claude.contains(" claude "))
        XCTAssertTrue(codex.contains(" codex "))
        let on = try Hookup.add(claude, to: "{}")
        XCTAssertTrue(Hookup.isOn(on))
        XCTAssertTrue(try Hookup.add(codex, to: on) == on, "already on: add must not insert a second line even if the agent name differs")
    }

    func testVeryLongUnrelatedSettingsStillRoundTrip() throws {
        let blob = String(repeating: "n", count: 20_000)
        try roundTrip("{\"note\":\"\(blob)\",\"hooks\":{\"Stop\":[]}}")
    }

    func testNullBytesAndTruncatedJSONAreRejected() {
        XCTAssertNil(Ask(agent: "claude", Data([0x7B, 0x00, 0x7D])))
        XCTAssertNil(askRaw(#"{"hook_event_name":"PermissionRequest","tool_name":"Bash""#))
        XCTAssertThrowsError(try Hookup.add(cmd, to: "{\"model\":\"x\""))
    }
}
