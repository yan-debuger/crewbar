import XCTest
@testable import CrewbarCore

/// Keys are often kept in the environment, and it takes no file to print them: `jq -n env` opens nothing and tells all.
/// That is held like any other way to a key, and is no part of the habit of looking at files.
final class SpillTests: XCTestCase {
    var here = ""
    let fm = FileManager.default
    override func setUpWithError() throws {
        here = NSTemporaryDirectory() + "crewbar-spill-" + UUID().uuidString
        try fm.createDirectory(atPath: here + "/cfg", withIntermediateDirectories: true)
        here = Reach.real(here)!
        for f in ["package.json", "data.json", "pick.jq", "cfg/mod.jq"] { try "{}\n".write(toFile: here + "/" + f, atomically: true, encoding: .utf8) }
    }
    override func tearDownWithError() throws { try? fm.removeItem(atPath: here) }
    func ask(_ c: String) -> Ask { Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": here, "tool_name": "Bash", "tool_input": ["command": c]]))! }

    static let spills = ["jq -n env", "jq -n '$ENV'", "jq -n '$ENV.OPENAI_API_KEY'", "jq 'env.OPENAI_API_KEY' package.json", "jq -c '[env]' package.json", "jq -n '.|env'", "jq -n 'env|keys'", "jq -n '$ENV|keys'", "jq -n '{a: $ENV}'",
                         "jq -n '\"\\(env)\"'", "jq -n '[env][]'", "cat package.json | jq env", "ls && jq -n env", "jq -n env | head -3", "jq -n --arg x 1 env",
                         "npm run env", "npm run -s env", "npm run env | grep KEY", "yarn run env", "pnpm run env", "bun run env",
                         "npm run --workspace foo env", "npm run -w foo env", "npm run -sw foo env", "npm run --workspace=foo env", "npm run env --workspace foo", "pnpm run --filter api env"]
    /// What it would do is in a file, not on the card.
    static let unseen = ["jq -n -f pick.jq", "jq -nf pick.jq", "jq -n --from-file pick.jq", "jq -f pick.jq data.json", "jq --from-file=pick.jq data.json", "jq -n -L cfg 'import \"mod\" as m; m::f'", "jq -L cfg -n 'include \"mod\"; f'", "jq -n 'import \"mod\" as $m; $m'", "jq --library-path cfg -n 1", "jq --from pick.jq data.json", "jq --lib cfg -n 1", "jq --stream-errors . data.json", "jq -nL cfg 1"]
    static let everyday = ["jq . package.json", "jq -r .name package.json", "jq '.scripts | keys' package.json", "jq -c .dependencies package.json", "cat data.json | jq '.items[0]'", "jq .environment data.json", "jq '.envelope.id' data.json", "jq -r '.name, .version' package.json",
                           "jq --arg v 2 '.version == $v' package.json", "jq input_filename data.json", "jq -S . data.json", "jq 'length' data.json", "jq '.included' data.json", "jq '.imports | length' data.json",
                           "npm run build", "npm run lint", "npm run test:env", "npm run environment", "npm test", "yarn run build", "pnpm run dev", "pnpm run check",
                           "jq -rc .name package.json", "jq --indent 2 . data.json", "jq --tab -S . data.json", "jq -e .ok data.json", "jq --slurpfile a data.json -n '$a'", "jq --raw-output .name package.json",
                           "npm run -w foo build", "npm run --workspace foo lint", "npm run build --workspace=foo", "pnpm run --filter api test", "npm test -w foo", "npm ls --depth 1"]

    func testPrintingTheEnvironmentIsHeld() { for c in Self.spills { let a = ask(c); XCTAssertEqual(a.way, .marked, c); XCTAssertEqual(a.care, .secret, c); XCTAssertNil(a.habit, c); XCTAssertFalse(a.whole, c) }
        let a = ask("jq -rn '@sh \"\\(env.HOME)\"'"); XCTAssertEqual(a.way, .marked); XCTAssertNil(a.habit)          // a word that starts with @ was held already
    }
    func testAProgramFromAFileIsHeld() { for c in Self.unseen { let a = ask(c); XCTAssertEqual(a.way, .marked, c); XCTAssertEqual(a.care, .unknown, c); XCTAssertNil(a.habit, c) } }
    func testEverydayOnesStayAClick() { for c in Self.everyday { let a = ask(c); XCTAssertEqual(a.way, .click, "\(c): \(String(describing: a.care))"); XCTAssertNotNil(a.habit, c) } }

    /// A workspace is no script: the habit is kept under what really runs.
    func testAWorkspaceIsNotTheScript() {
        XCTAssertEqual(ask("npm run -w foo build").sort, "npm run build"); XCTAssertEqual(ask("npm run --workspace foo build").sort, ask("npm run build").sort)
        XCTAssertNotEqual(ask("npm run -w foo build").habit, ask("npm run -w foo lint").habit); XCTAssertEqual(ask("pnpm run --filter api test").sort, "pnpm run test")
    }

    /// Looking at files may be a habit by now, and so may the project's own scripts. This is no part of either.
    func testAnOldHabitDoesNotLetItThrough() {
        var h = Habit(); h.yes = 20; h.passed = 9; h.asked = Date()
        let place = ask("ls").place
        let book = HabitBook(folder: nil, habits: Dictionary(uniqueKeysWithValues: ["read", "npm run env", "yarn run env", "pnpm run env", "bun run env"].map { (place + "\n" + $0, h) }))
        XCTAssertNil(book.meets(ask("jq . package.json")))          // the habit is there and works
        let before = book.entries.count
        for c in Self.spills + Self.unseen { XCTAssertEqual(book.meets(ask(c)), 0, c); XCTAssertNil(book.answered(ask(c), true), c) }
        XCTAssertEqual(book.entries.count, before)
        XCTAssertNil(book.meets(ask("jq . package.json")))
    }
    func testYesesToOneTeachNothing() {
        let book = HabitBook(folder: nil)
        for _ in 0..<12 { let a = ask("jq -n env"); XCTAssertEqual(book.meets(a), 0); XCTAssertNil(book.answered(a, true)) }
        XCTAssertTrue(book.kept.isEmpty)
    }

    /// What jq really prints, asked of jq itself with one made-up name in an otherwise empty environment.
    func testAgainstTheRealJq() throws {
        guard let jq = ["/usr/bin/jq", "/opt/homebrew/bin/jq", "/usr/local/bin/jq"].first(where: { fm.isExecutableFile(atPath: $0) }) else { throw XCTSkip("jq is not installed") }
        for c in Self.spills + Self.everyday where c.hasPrefix("jq ") && !c.contains("|") && !c.contains("&&") {
            let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: jq); p.currentDirectoryURL = URL(fileURLWithPath: here); p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            p.environment = ["CREWBAR_MADE_UP": "tide-tables-4417"]; p.arguments = Array(Familiar.split(c)![0].dropFirst())
            try p.run(); let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
            if text.contains("tide-tables-4417") || text.contains("CREWBAR_MADE_UP") { XCTAssertEqual(ask(c).care, .secret, "\(c) prints \(text)") }
            else if Self.spills.contains(c) { XCTAssertTrue(c.contains("OPENAI"), "\(c) was expected to print the environment") }
        }
    }
}
