import XCTest
@testable import CrewbarCore

/// A command that goes through whole folders takes a click like before, but it may come across a hidden file or a key on the way.
/// So it never becomes a habit, and one learned before no longer lets it through.
final class HabitSweepTests: XCTestCase {
    var here = "", home = ""
    let fm = FileManager.default
    override func setUpWithError() throws {
        here = NSTemporaryDirectory() + "crewbar-sweep-" + UUID().uuidString
        for d in ["p/src/deep", "p/docs", "p/web"] { try fm.createDirectory(atPath: here + "/" + d, withIntermediateDirectories: true) }
        here = Reach.real(here)! + "/p"; home = here + "/../kept"
        for f in [".env", "src/.env", "src/a.swift", "src/b.swift", "src/deep/c.swift", "docs/one.md", "docs/two.md", "web/.env.local", "README.md", "package.json"] { try "KEY\n".write(toFile: here + "/" + f, atomically: true, encoding: .utf8) }
    }
    override func tearDownWithError() throws { try? fm.removeItem(atPath: here + "/..") }
    func ask(_ c: String, agent: String = "claude") -> Ask { Ask(agent: agent, try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": here, "tool_name": "Bash", "tool_input": ["command": c]]))! }

    static let sweeps = ["grep -r KEY .", "grep -r KEY", "grep -rn KEY src", "grep -rn KEY src docs", "grep -r KEY src/*", "grep -r KEY s*c/*", "grep --recursive KEY src", "grep -rn -A 3 KEY src/a.swift", "grep -r -e KEY .", "grep -r --include='*' KEY .", "grep -r --include='*.json' KEY .",
        "grep -r --include='*.swift' --include='*.yaml' KEY .", "grep -r --exclude='*.md' KEY .", "grep -r KEY src/a.swift docs", "cd src && grep -r KEY .", "ls && grep -r KEY .", "grep -r KEY . | head -5", "grep -r KEY gone",
        "rg --hidden KEY", "rg --hidden KEY src", "rg -. KEY", "rg -n. KEY", "rg -u KEY", "rg -uu KEY", "rg -nuu KEY src", "rg -uuu KEY", "rg --unrestricted KEY", "rg --no-ignore KEY", "rg --no-ignore-vcs KEY", "rg -g '*' KEY", "rg -g 'src/**' KEY", "rg -g '*.json' KEY", "rg --glob='**/*' KEY", "rg -g '*.swift' -g '*.yml' KEY", "rg -tall KEY", "rg -t all KEY", "rg -tsh KEY", "rg --type=json KEY", "rg --type yaml KEY", "rg --type-add 'x:*' -tx KEY", "rg --hidden -g '!*.md' KEY", "rg -C2tsh KEY", "rg -C2g '*' KEY",
        "diff src docs", "diff -r src docs", "diff -rq src docs", "diff -u src/a.swift docs", "diff --recursive src docs", "git diff --no-index src docs", "git diff src docs",
        "rsync -a docs/ out/", "rsync -a src out", "rsync -a src/* out/", "rsync -a s*c/* out", "rsync -a gone/ out",
        "git add .", "git add ./", "git add -A", "git add --all", "git add -Av", "git add src", "git add src/", "git add src/*", "git add -- .", "git add '*'", "git add 'src/*'", "git add -A && git commit -m 'Fix the tide'", "git add src/a.swift docs", "cd src && git add .", "git stash push -u", "git stash push --include-untracked", "git stash push -um x", "git stash show -u", "git stash show -p -u"]
    static let learned = ["cat src/a.swift", "cat src/*.swift", "cat README.md src/a.swift", "head -3 docs/*", "wc -l src/*.swift", "ls -la", "ls -R src", "ls src/*", "du -sh src", "grep -n KEY src/a.swift", "grep KEY src/*.swift", "grep -r KEY README.md", "grep -rn KEY src/a.swift docs/one.md", "grep -rn --include='*.swift' KEY .", "grep -rn --include='*.swift' --include='*.md' KEY src", "grep -rn --include '*.ts' KEY .",
        "rg KEY", "rg KEY src", "rg -n KEY src docs", "rg -g '*.swift' KEY", "rg -g '*.{swift,md}' KEY", "rg -g '!*.md' KEY", "rg -tswift KEY", "rg -t py KEY src", "rg --type=ts KEY", "rg -Tjson KEY", "rg --hidden -g '*.swift' KEY", "rg -i 'x -u y' src", "rg --hidden KEY README.md",
        "diff src/a.swift src/b.swift", "diff -u docs/one.md docs/two.md", "rsync -a README.md out/", "rsync -a docs/one.md docs/two.md out", "git diff", "git diff src", "git diff HEAD -- src docs", "git diff main..dev", "git log -p", "git show HEAD", "git status", "git blame src/a.swift",
        "git add src/a.swift", "git add src/a.swift docs/one.md", "git add src/*.swift", "git add -u", "git add -u .", "git add '*.swift'", "git add gone.swift", "git commit -am x", "git commit -m 'Add . and -A'", "npm test", "git push", "git stash", "git stash push -m 'Before -u'", "git stash show -p", "git stash list", "grep -r KEY d*s/*"]

    func testStillOneClickButNeverAHabit() { for c in Self.sweeps { let a = ask(c); XCTAssertEqual(a.way, .click, "\(c): \(String(describing: a.care))"); XCTAssertNil(a.habit, c); XCTAssertTrue(a.whole, c) } }
    /// Since then: a folder that brings hidden files of its own to where it is copied is held like an edit of one, and grep goes into folders only when it says -r in full.
    func testSomeOfThemAreHeldNow() {
        for c in ["rsync -a src/ out/", "rsync -av . out", "rsync -a --exclude=.git . out"] { let a = ask(c); XCTAssertEqual(a.way, .marked, c); XCTAssertEqual(a.care, .dot, c); XCTAssertNil(a.habit, c) }
        for c in ["grep --rec KEY .", "grep -d recurse KEY src", "grep --directories=recurse KEY src", "grep --di=recurse KEY"] { let a = ask(c); XCTAssertEqual(a.way, .marked, c); XCTAssertEqual(a.care, .unknown, c); XCTAssertNil(a.habit, c) }
    }
    func testEverythingElseIsLearnedAsBefore() { for c in Self.learned { let a = ask(c); XCTAssertEqual(a.way, .click, "\(c): \(String(describing: a.care))"); XCTAssertNotNil(a.habit, c) } }

    /// The file on disk is the one an older version left behind.
    func testAnOldHabitDoesNotLetItThrough() throws {
        var h = Habit(); h.yes = 20; h.passed = 9; h.asked = Date()
        let place = ask("ls").place, old = ["read", "rsync", "git add", "git add, git commit", "git stash"]
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: old.map { (place + "\n" + $0, h) })).write(to: URL(fileURLWithPath: home + "/habits.json"))
        let book = HabitBook(folder: home)
        XCTAssertNil(book.meets(ask("cat src/a.swift"))); XCTAssertNil(book.meets(ask("git add src/a.swift"))); XCTAssertNil(book.meets(ask("rsync -a README.md out")))          // the habits are there and work
        let before = book.entries.count
        for c in Self.sweeps { XCTAssertEqual(book.meets(ask(c)), 0, c); XCTAssertNil(book.answered(ask(c), true), c) }
        XCTAssertEqual(book.entries.count, before)
        for c in Self.sweeps { _ = book.answered(ask(c), false) }          // and a no to one says nothing about the rest
        XCTAssertNil(book.meets(ask("cat src/a.swift")))
    }
    func testYesesToOneTeachNothing() {
        let book = HabitBook(folder: home)
        for _ in 0..<12 { let a = ask("grep -r KEY ."); XCTAssertEqual(book.meets(a), 0); XCTAssertNil(book.answered(a, true)) }
        XCTAssertTrue(book.kept.isEmpty); XCTAssertEqual(book.meets(ask("cat src/a.swift")), 0)
    }
    /// What rg really opens, asked of rg itself: with nothing on the command that says so, a pattern or a type brings the hidden files back in.
    func testAgainstTheRealRg() throws {
        guard let rg = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map({ $0 + "/rg" }).first(where: { fm.isExecutableFile(atPath: $0) }) else { throw XCTSkip("rg is not on PATH") }
        for c in (Self.sweeps + Self.learned) where c.hasPrefix("rg ") {
            let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: rg); p.currentDirectoryURL = URL(fileURLWithPath: here); p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            var words = Array(Familiar.split(c)![0].dropFirst()); if !words.contains(where: { ["src", "docs", "README.md"].contains($0) }) { words.append(".") }
            p.arguments = ["--no-config", "-l"] + words
            try p.run(); let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
            if text.contains(".env") { XCTAssertNil(ask(c).habit, "\(c) opens \(text)") }
        }
    }
}
