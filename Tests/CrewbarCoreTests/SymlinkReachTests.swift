import XCTest
@testable import CrewbarCore

/// A link in the folder must not let a command that looks close by be allowed on the card.
/// Real folders in the temporary directory, nothing else is touched.
final class SymlinkReachTests: XCTestCase {
    var top: URL!, here: URL!, away: URL!
    let fm = FileManager.default

    override func setUpWithError() throws {
        top = fm.temporaryDirectory.appendingPathComponent("crewbar-reach-\(UUID().uuidString)")
        here = top.appendingPathComponent("app"); away = top.appendingPathComponent("away")
        for d in [here!, away!, here.appendingPathComponent("src"), here.appendingPathComponent("skel")] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        try "TOKEN=x\n".write(to: away.appendingPathComponent("creds"), atomically: true, encoding: .utf8)
        try "a\n".write(to: here.appendingPathComponent("src/a.txt"), atomically: true, encoding: .utf8)
        try "b\n".write(to: here.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        try link("link", "../away")                                       // relative, the way a repository carries it
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: top) }

    func ask(_ command: String, cwd: String? = nil) -> Ask {
        Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": cwd ?? here.path, "tool_name": "Bash", "tool_input": ["command": command]]))!
    }
    func link(_ name: String, _ to: String) throws { try fm.createSymbolicLink(atPath: here.appendingPathComponent(name).path, withDestinationPath: to) }
    /// Fine by the words alone, stopped only by what is on the disk.
    func stopped(_ c: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(ask(c, cwd: "/w/app").whole, "the words alone should pass: \(c)", file: file, line: line)
        let a = ask(c)
        XCTAssertFalse(a.whole, c, file: file, line: line); XCTAssertTrue(a.linked, c, file: file, line: line); XCTAssertTrue(a.known, c, file: file, line: line)
    }

    func testALinkOutOfTheFolderCannotBeAllowedHere() {
        for c in ["tsc link/outside.ts --noEmit", "pytest link", "eslint link", "cat link/creds", "head -5 link/creds", "rsync -a skel/ link/", "mkdir -p link/sub", "touch link/new",
                  "cd link && make", "cd link && git push", "npm test --workspace=link", "grep -rn TOKEN link", "ls link/", "cat src/../link/creds", "cat ./link//creds", "cat ../app/link/creds",
                  "git diff --no-index /dev/null link/creds"] { stopped(c) }
    }
    func testAnAbsoluteNameIntoTheFolderIsWalkedToo() throws {
        stopped("cat \(here.path)/link/creds")
        try fm.createSymbolicLink(atPath: top.appendingPathComponent("alias").path, withDestinationPath: "app")          // the folder under another name, like /tmp and /private/tmp
        stopped("cat \(top.path)/alias/link/creds")
        XCTAssertTrue(ask("cat /etc/hosts").whole)                       // says it is elsewhere, and the card shows that
        XCTAssertTrue(ask("cat ../x").whole)                             // so does a plain ..
    }
    func testDotDotAfterALinkIsNotWhereItLooks() throws {
        try fm.createDirectory(at: here.appendingPathComponent("a"), withIntermediateDirectories: true)
        try link("a/self", "..")                                          // the folder itself, so the link alone is fine
        XCTAssertTrue(ask("cat a/self/b.txt").whole)
        stopped("cat a/self/../../away/creds")                           // reads like ./away/creds, lands in the folder next door
        stopped("rsync -a skel/ a/self/../../away/")
        stopped("cat ../../\(top.lastPathComponent)/app/link/creds")    // climbs out twice and back in, then through the link
    }
    func testALinkThatStaysInsideIsFine() throws {
        try link("alias", "src")
        for c in ["cat alias/a.txt", "cd alias && ls", "ls alias", "cat src/a.txt", "rsync -a skel/ out/", "mkdir -p build/x", "diff -ru src skel", "git add .", "git commit -m 'Fix the tide'"] { XCTAssertTrue(ask(c).whole, c) }
    }
    func testADanglingLinkCountsAsOut() throws {
        try link("made", "../away/newfile")                              // touch would create the file over there
        stopped("touch made")
        try link("loop", "loop")
        stopped("cat loop/x")                                            // goes round and round: not inside either
    }
    func testAPatternThatCouldPickUpALink() throws {
        try link("a-link", "../away")
        try link("src/inner", "../../away")
        stopped("ls a*")
        stopped("ls src/*/creds")
        XCTAssertTrue(ask("ls b*").whole)
        XCTAssertTrue(ask("ls skel/*/x").whole)
        XCTAssertTrue(ask("grep 'q*/b' skel").whole)                     // a pattern that matches nothing on the disk stays a pattern
        XCTAssertTrue(ask("prettier --check 'skel/**/*.ts'").whole)
        stopped("prettier --check 'src/**/*.ts'")                        // somewhere below, a link leads out
        XCTAssertFalse(ask("cd s* && cat x").whole)                      // which folder cd lands in is up to the pattern
    }
    func testEveryPlaceCdMayHaveLeftUsIn() throws {
        try link("src/inner", "../../away")
        stopped("cd src && cat inner/creds")
        stopped("cd nothere; cat link/creds")                            // cd failed, cat still runs in the folder
    }
    func testEveryWayAWordCanCarryAFile() throws {
        try link("-secret", "../away/creds")
        try link("a=b", "../away/creds")
        stopped("cat -- -secret")
        stopped("grep -f -secret x .")
        stopped("grep -fa=b x .")
        stopped("grep -flink/creds x .")
        stopped("grep -" + String(repeating: "i", count: 70) + "flink/creds x .")          // only a flag that takes a file can have one glued to it
        stopped("jq -n --rawfile t link/creds '$t'")
        XCTAssertTrue(ask("grep -rn TOKEN src").whole)
        XCTAssertTrue(ask("rsync -a --exclude=x skel/ out/").whole)
    }
    func testDiffReadsWhatIsInsideTheFoldersItIsGiven() throws {
        try fm.createDirectory(at: here.appendingPathComponent("e1/deep"), withIntermediateDirectories: true)
        try fm.createDirectory(at: here.appendingPathComponent("e2"), withIntermediateDirectories: true)
        XCTAssertTrue(ask("diff e1 e2").whole)
        try link("e1/deep/key", "../../../away/creds")
        XCTAssertTrue(ask("diff e1 e2").whole)                           // without -r it only opens the names right there
        stopped("diff -ru e1 e2")
        try link("e1/key", "../../away/creds")
        stopped("diff e1 e2")
    }
    func testFollowingLinksIsNotAnEverydayFlag() {
        for c in ["grep -R x .", "grep -rS x .", "grep -rnS x .", "grep -O -r x .", "grep --dereference-recursive x .", "rg -L x", "rg -nL x", "rg --follow x", "ls -LR", "ls -laL", "du -L ."] {
            XCTAssertFalse(ask(c, cwd: "/w/app").known, c)
        }
        for c in ["grep -rn x .", "rg x", "ls -R", "du -sh .", "diff -u a b", "diff -ru a b", "git status"] { XCTAssertTrue(ask(c, cwd: "/w/app").whole, c) }
    }
    func testThePlaceIsWhereItReallyHappens() throws {
        let a = ask("cat creds", cwd: here.appendingPathComponent("link").path)
        let real = Reach.real(away.path)!, home = NSHomeDirectory()
        XCTAssertEqual(a.place, real == home || real.hasPrefix(home + "/") ? "~" + real.dropFirst(home.count) : real)
        XCTAssertTrue(a.whole)                                           // inside the folder the card now names
        XCTAssertFalse(ask("ls", cwd: NSHomeDirectory() + "x/y").place.hasPrefix("~"))          // a neighbour of home is not home
    }
    func testNoFolderOnThisDiskMeansTheWordsAlone() {
        XCTAssertTrue(ask("cat link/creds", cwd: "/w/app").whole)
        XCTAssertEqual(ask("ls", cwd: "/w/app").place, "/w/app")
    }
}
