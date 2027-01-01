import XCTest
@testable import CrewbarCore

/// A pattern names files without saying them. One that can pick up `.env`, a key or anything hidden is held and never becomes a habit,
/// whatever way it is quoted. What a pattern really picks up is left to the real bash and zsh.
final class GlobReachTests: XCTestCase {
    var here: URL!
    let fm = FileManager.default

    override func setUpWithError() throws {
        here = fm.temporaryDirectory.appendingPathComponent("crewbar-glob-\(UUID().uuidString)")
        for d in ["src/deep", "conf", "notes", ".github", "src/.cache"] { try fm.createDirectory(at: here.appendingPathComponent(d), withIntermediateDirectories: true) }
        for f in [".env", ".envrc", "src/.env", "src/deep/.env", ".github/ci.yml", "src/.cache/x", "conf/prod.env", "conf/id_rsa", "conf/server.pem", "conf/app.toml",
                  "src/a.swift", "src/b.swift", "src/env.swift", "src/deep/c.swift", "notes/one.txt", "README.md", "env.txt"] { try "x\n".write(to: here.appendingPathComponent(f), atomically: true, encoding: .utf8) }
        try fm.createSymbolicLink(atPath: here.appendingPathComponent("notes/two.txt").path, withDestinationPath: "../.env")
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: here) }

    func ask(_ command: String, cwd: String? = nil) -> Ask {
        Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": cwd ?? here.path, "tool_name": "Bash", "tool_input": ["command": command]]))!
    }
    func held(_ all: [String], cwd: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        for c in all { let a = ask(c, cwd: cwd); XCTAssertEqual(a.way, .marked, c, file: file, line: line); XCTAssertNil(a.habit, c, file: file, line: line); XCTAssertFalse(a.whole, c, file: file, line: line) }
    }
    func clicked(_ all: [String], file: StaticString = #filePath, line: UInt = #line) {
        for c in all { let a = ask(c); XCTAssertEqual(a.way, .click, "\(c): \(String(describing: a.care))", file: file, line: line); if !a.sweeps { XCTAssertNotNil(a.habit, c, file: file, line: line) } }
    }

    func testHiddenNamesByPattern() {
        let all = ["cat .e*", "head .e*", "head -5 .e*", "tail -n 3 .en*", "grep KEY .e*", "grep -n KEY ./.e*", "cat .*", "cat .*v", "cat ./.e*", "cat src/.e*", "cat src/*/.e*", "cat src/**/.e*", "cat .e*/x", "cat .gith*/ci.yml",
                   "rg KEY .e*", "wc -l .e*", "diff .e* README.md", "jq . .e*", "git diff --no-index README.md .e*", "git add .e*", "ls && cat .e*", "cat README.md .e*", "cd src && cat .e*", "cat $PWD/.e*", "cat \"$PWD\"/.e*"]
        held(all); held(all, cwd: "/w/app")          // the words are enough: it may be there by the time it runs
    }
    func testQuotesChangeNothing() {
        held([#"cat ."e"*"#, "cat '.'e*", #"cat ".e"*"#, #"cat """.e*"#, "cat .''e*", "cat src/'.'e*", #"cat "src/."*"#, #"cat 'src'/".e"*"#], cwd: "/w/app")
    }
    func testOtherPatterns() {
        held(["cat .en?", "cat .[e]nv", "cat .[!x]nv", "cat {.env,README.md}", "cat .{e,x}nv", "cat ?env", "cat [.]env", "cat src/?env", "cat */.e*", "cat *", "cat .e\\*", "cat \\.e*", "cat .e*(D)"], cwd: "/w/app")
    }
    func testHomeByPattern() {
        held(["cat ~/.e*", "cat ~/.ss*/id*", "cat ~/.a*/cred*", "cat $HOME/.n*", "cat ~/Lib*/x", "cat \"$HOME\"/.e*", "cat ~+/.e*"], cwd: "/w/app")
    }
    func testKeysByPattern() {
        held(["cat conf/id_*", "cat conf/id_r*", "cat conf/cred*", "cat conf/*.pem", "cat conf/*.env", "cat conf/p*.env"], cwd: "/w/app")
        held(["cat conf/*", "cat conf/p*", "cat conf/s*", "cat conf/i*", "cat con*/*", "cat src/../conf/s*", "cd conf && cat s*", "cat notes/*", "cat notes/two.txt"])          // it is on the disk
    }
    /// Glued to the folder's name it is another folder.
    func testGluedToAName() { held(["cat $PWD*/config", "cat \"$PWD\"-old/config", "cat $HOME*/x"], cwd: "/w/app") }
    /// git, rg and grep read some patterns themselves, quoted or not.
    func testPatternsForTheProgram() {
        held(["git diff -- '.e*'", "git diff '.en?'", "git log -p -- 'src/.e*'", "git diff ':(glob).e*'", "git add '.[e]nv'", "rg --hidden -g '.e*' KEY", "rg --hidden -g'.e*' KEY", "rg --hidden --glob='.e*' KEY", "rg --hidden --iglob '.E*' KEY",
              "rg --hidden -g '?env' KEY", "rg --hidden -g '[.]env' KEY", "rg --hidden -g '.{e,x}nv' KEY", "grep -r --include='.e*' KEY .", "grep -r --include '.e*' KEY .", "grep -r --inc='.en?' KEY ."], cwd: "/w/app")
    }
    /// Their star takes a leading dot too, so `*env` is as good as `.env`.
    func testKeysByAPatternForTheProgram() {
        held(["rg -g '*.env' KEY conf", "rg --hidden -g '*env' KEY", "rg --hidden -g '*nv' KEY", "rg -g '*.ENV' KEY conf", "rg --glob='*.env' KEY conf", "rg -g 'id_*' KEY conf", "rg -g '*rsa' KEY conf", "rg -g 'cred*' KEY conf", "rg -g '*.pem' KEY", "rg -g '*.{env,swift}' KEY", "rg --hidden -g '{x,.e*}' KEY",
              "rg --hidden --type-add 'k:*.env' -tk KEY", "rg --hidden --type-add='k:.e*' -tk KEY", "grep -r --include='*.env' KEY .", "grep -r --include='id_*' KEY conf", "grep -r --include '*nv' KEY .",
              "git diff -- 'conf/*.env'", "git diff '*nv'", "git blame 'conf/id_*'", "git log -p -- 'conf/id_*'", "git show HEAD -- '*.env'", "git commit -m x .e*", "git commit -m x -- '.e*'"], cwd: "/w/app")
        held(["git diff -- 'conf/s*'"])
    }
    func testEverydayPatternsForTheProgram() {
        clicked(["rg -g '*.swift' x src", "rg -g '[A-Z]*.swift' x src", "rg -g 'src/**' x", "rg -g '!*.env' x src", "rg -g '*.env.example' x src", "grep -rn --include='*.swift' x src", "git diff -- 'src/*.swift'", "git add '*.swift'", "git log --grep='.*fix'",
                 "git commit -m '? why'", "git commit -m 'Drop x, .foo*'", "git commit -m 'Set $HOMEDIR'"])
    }
    func testEverydayPatternsStayAClick() {
        clicked(["cat src/*", "cat src/*.swift", "wc -l src/*.swift", "head -3 src/deep/*", "ls src/*", "git add src/*.swift", "git diff src/*", "cat READ*", "cat env*", "grep -n x src/*.swift", "cat src/**/*.swift", "cat conf/*.toml", "cat .github/ci.yml", "cat .github/*",
                 "grep -n '.*x' README.md", "grep '.e*' README.md", "grep -E '^.*(a|b)' README.md", "rg '.*x' src", "rg -g '*.{swift,md}' x src", "rg -g '!.git' x src", "git diff -- 'src/*.swift'", "echo '.*'", "cat $PWD/src/*.swift",
                 "grep -r KEY .", "rg --hidden KEY"])
    }

    /// Thousands of ways to write a word. Whenever the real shell hands the program something hidden or secret, a click is not enough.
    func testAgainstRealShells() throws {
        var rng = Seeded(7)
        let bits = [".", ".", "e", "*", "*", "n", "v", "env", "src/", "conf/", "deep/", "./", "'.'", "\".e\"", "''", "\"\"", "'*'", "?", "[e]", "[.]", "{e,x}", "{.,x}", "**/", "s", "id_", "$PWD/", "\"$PWD\"/", "../"]
        var words: Set<String> = [".e*", "src/*"]
        while words.count < 4000 { words.insert((0..<Int.random(in: 1...5, using: &rng)).map { _ in bits.randomElement(using: &rng)! }.joined()) }
        let list = Array(words), dir = fm.temporaryDirectory.appendingPathComponent("crewbar-glob-list-\(UUID().uuidString)"); defer { try? fm.removeItem(at: dir) }
        try list.joined(separator: "\n").appending("\n").write(to: dir, atomically: true, encoding: .utf8)
        var seen = 0
        for shell in [["/bin/bash", "--norc", "--noprofile"], ["/bin/zsh", "-f"]] {
            let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: shell[0]); p.currentDirectoryURL = here; p.standardOutput = out; p.standardError = FileHandle.nullDevice
            p.arguments = shell.dropFirst() + ["-c", #"n=0; while IFS= read -r w; do eval "for f in $w; do [ -f \"\$f\" ] && printf '%s\t%s\n' $n \"\$f\"; done" 2>/dev/null; n=$((n+1)); done < "$1""#, "x", dir.path]
            try p.run(); let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
            for l in text.split(separator: "\n") {
                let f = l.split(separator: "\t", maxSplits: 1); guard f.count == 2, let n = Int(f[0]) else { continue }
                let real = Reach.real(f[1].hasPrefix("/") ? String(f[1]) : here.path + "/" + f[1]) ?? "", root = Reach.real(here.path)! + "/", rest = real.hasPrefix(root) ? String(real.dropFirst(root.count)) : real
                guard Ask.secret(rest) || rest.hasPrefix(".") && rest.hasPrefix(".github") == false || rest.contains("/.cache") else { continue }
                seen += 1; let a = ask("cat " + list[n])
                XCTAssertNotEqual(a.way, .click, "\(shell[0]): cat \(list[n]) opens \(rest)"); XCTAssertNil(a.habit)
            }
        }
        XCTAssertGreaterThan(seen, 100)          // or the shells were never really asked
    }
    struct Seeded: RandomNumberGenerator { var s: UInt64; init(_ s: UInt64) { self.s = s }; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
}
