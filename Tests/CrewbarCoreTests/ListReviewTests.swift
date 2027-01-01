import XCTest
@testable import CrewbarCore

/// The list gone through once more after a teammate's review, program by program: what looks like reading but tells the environment,
/// empties a file, starts another program, signs in somewhere else, or runs in a folder that is only made up as a repository.
final class ListReviewTests: XCTestCase {
    var here = ""
    let fm = FileManager.default
    override func setUpWithError() throws {
        here = NSTemporaryDirectory() + "crewbar-list-" + UUID().uuidString
        for d in ["src", "cfg", "tpl/.vscode", "skel", "out", ".git/hooks", ".git/objects", ".git/refs", "conf", "node_modules/.bin", "bait/objects", "bait/refs", "bait/deeper", "pnp", "half/.git", "web"] {
            try fm.createDirectory(atPath: here + "/" + d, withIntermediateDirectories: true)
        }
        here = Reach.real(here)!
        for f in ["package.json", "a.json", "src/a.swift", "cfg/x.json", "tpl/a.txt", "skel/a.txt", "conf/server.key", "conf/.env", ".git/HEAD", ".git/config", "bait/HEAD", "bait/config",
                  "node_modules/.bin/prettier", "pnp/.pnp.cjs", "pnp/package.json", "web/package.json", ".dev.vars", ".flaskenv"] {
            try "{}\n".write(toFile: here + "/" + f, atomically: true, encoding: .utf8)
        }
    }
    override func tearDownWithError() throws { try? fm.removeItem(atPath: here) }

    func ask(_ c: String, in folder: String? = nil) -> Ask {
        Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": folder ?? here, "tool_name": "Bash", "tool_input": ["command": c]]))!
    }
    func held(_ cs: [String], _ care: Ask.Care? = nil, in folder: String? = nil, line: UInt = #line) {
        for c in cs {
            let a = ask(c, in: folder)
            XCTAssertEqual(a.way, .marked, c, line: line); XCTAssertNil(a.habit, c, line: line); XCTAssertFalse(a.whole, c, line: line)
            if let care { XCTAssertEqual(a.care, care, c, line: line) }
        }
    }
    func clicked(_ cs: [String], in folder: String? = nil, line: UInt = #line) {
        for c in cs { let a = ask(c, in: folder); XCTAssertEqual(a.way, .click, "\(c): \(String(describing: a.care))", line: line); XCTAssertTrue(a.whole, c, line: line) }
    }

    // MARK: gh

    /// gh filters with the same language as jq, and there `env` is the environment too.
    func testGhFiltersLikeJq() {
        held(["gh pr list --json title -q env", "gh pr list --json title --jq env.TOKEN", "gh pr list --json title --jq=env", "gh pr view 1 --json title -cq '$ENV'", "gh run list --json name -q '.[]|env'",
              "gh issue list --json title --jq '[env]'"], .secret)
        held(["gh pr list --json title -qenv", "gh pr list --json title -q=env"])          // glued to the flag: not read as a filter here, so not allowed on a click either
        clicked(["gh pr list --json title --jq '.[].title'", "gh pr view 12 --json env -q .title", "gh pr list --search env", "gh pr list --search 'fix env vars'", "gh issue list -q '.[] | .title' --json title",
                 "gh run list -L 5", "gh pr diff 12 --name-only", "gh pr checks 12 --required", "gh issue view 7 --comments", "gh pr status"])
    }
    /// Pointed at another server, gh sends that server whatever token it has for it.
    func testGhStaysWithGitHub() {
        held(["gh pr view https://git.example.com/o/r/pull/1", "gh pr list -R git.example.com/o/r", "gh pr list --repo=git.example.com/o/r", "gh issue list --repo git.example.com/o/r",
              "gh pr list -R http://github.com/o/r", "gh pr view https://github.com.example.net/o/r/pull/1", "gh pr list -cR git.example.com/o/r", "gh pr list -R git@git.example.com:o/r", "gh pr list --repo=git@git.example.com:o/r", "gh pr list --hostname git.example.com", "gh pr view 1 --web", "gh pr list --wibble"], .unknown)
        clicked(["gh pr list -R cli/cli", "gh pr list --repo cli/cli", "gh pr list --repo=cli/cli", "gh pr view https://github.com/cli/cli/pull/1", "gh pr list -R https://github.com/cli/cli", "gh pr view feature/a/b"])
    }

    // MARK: npm and the like

    /// `run` starts what the project calls by that name. Short of that, yarn takes a tool the project has installed and bun any program on the Mac.
    func testYarnAndBunAlsoStartTools() {
        held(["bun run curl example.com", "bun run sh x", "bun run build", "bun run --silent build", "bun run --filter web build"], .unknown)
        held(["yarn run prettier", "yarn run prettier -- --write .", "yarn run -s prettier", "cd web && yarn run prettier", "cd pnp && yarn run build", "cd pnp; yarn run lint"], .unknown)
        held(["yarn run env", "npm run env", "pnpm run env", "bun run env"], .secret)
        held(["vitest init browser", "vitest init"], .unknown)
        // What npm reads as the name of a workspace is the script to the others.
        held(["yarn run -w prettier build", "yarn run --workspace web build", "yarn run --filter web build", "pnpm run -w migrate build", "pnpm run --workspace web build", "bun test -w x"], .unknown)
        clicked(["pnpm run --filter web build", "npm run --workspace web build", "npm run -w web build", "npm ls --depth 1", "yarn run -s build", "pnpm run build --filter web"])
        clicked(["npm run build", "npm run prettier", "pnpm run build", "pnpm run prettier", "yarn run build", "yarn run lint", "yarn run test:unit", "cd web && yarn run build", "yarn test", "bun test", "npm test", "npm run -w web build", "npm run test:env",
                 "vitest run", "vitest run src", "vitest"])
    }
    /// The tool can be further up: a workspace keeps them at its top.
    func testAToolFurtherUp() throws {
        try fm.createDirectory(atPath: here + "/web/app", withIntermediateDirectories: true)
        held(["yarn run prettier"], .unknown, in: here + "/web/app")
        clicked(["yarn run build"], in: here + "/web/app")
        try fm.createSymbolicLink(atPath: here + "/node_modules/.bin/lint", withDestinationPath: "../nowhere")          // a tool is a link, and one that leads nowhere yet is still one
        held(["yarn run lint"], .unknown)
    }

    // MARK: grep

    /// One grep is not like the other: ugrep, which may go by that name, has flags that start programs or write a file. And some flags go into folders without saying -r.
    func testGrepOnlyWithFlagsWeKnow() {
        held(["grep --filter='txt:sh x' a src/a.swift", "grep --filter 'txt:sh x' a src/a.swift", "grep --pager=./x a src/a.swift", "grep --view=./x a src/a.swift", "grep --save-config=src/a.swift a", "grep --save-config a",
              "grep --config=x a src/a.swift", "grep ---x a src/a.swift", "grep -Q a", "grep -rnQ a src", "grep -d recurse KEY", "grep -drecurse KEY", "grep --di=recurse KEY", "grep --directories=recurse KEY", "grep --recurs a src",
              "grep -R a src", "grep -S a src", "grep -O a src", "grep --dereference-recursive a src", "grep -D read a src/a.swift", "grep -g '*.env' a", "grep -t sh a", "grep -z a src/a.swift", "grep -Z a src/a.swift", "grep --decompress a src/a.swift"], .unknown)
        // A flag that takes the next word takes `--` too, and then what follows is a flag again.
        held(["grep -e -- --filter=x src/a.swift", "grep --regexp -- --pager=./x src/a.swift", "grep -rn -A -- --save-config=x src"], .unknown)
        clicked(["grep -n a src/a.swift", "grep -rn a src", "grep -E 'a|b' src/a.swift", "grep -A3 -B 2 a src/a.swift", "grep -A 3 a src/a.swift", "grep -c a src/a.swift", "grep --color=always a src/a.swift", "grep -oP 'a' src/a.swift",
                 "grep -rl --exclude-dir=node_modules a src", "grep -m1 a src/a.swift", "grep -5 a src/a.swift", "ls | grep -i a", "grep --ignore-case a src/a.swift", "grep -Fxq a src/a.swift", "grep -e a -e b src/a.swift", "grep -f cfg/x.json src/a.swift",
                 "grep -rn --include='*.swift' a src", "grep -v -- --filter src/a.swift", "grep -rn -- --force src", "grep -- -x src/a.swift", "grep --help", "grep -e'foo.bar' src/a.swift", "grep -efilter src/a.swift", "grep -rnf cfg/x.json src/a.swift"])
    }

    /// rg the same way: what it may be told is on a list, and a flag that comes later is not.
    func testRgOnlyWithFlagsWeKnow() {
        held(["rg --pre=./x KEY", "rg --pre ./x KEY", "rg --pre-glob '*.pdf' KEY", "rg -z KEY", "rg --search-zip KEY", "rg -L KEY", "rg --follow KEY", "rg --hostname-bin=./x KEY", "rg --wibble KEY", "rg -nz KEY src",
              "rg -e -- --pre=./x src", "rg --regexp -- --pre=./x src", "rg --hid KEY"], .unknown)
        clicked(["rg KEY", "rg -n KEY src", "rg -g '*.swift' KEY", "rg -tswift KEY", "rg -C2 KEY src", "rg -e KEY -e OTHER src", "rg --glob='*.swift' KEY", "rg --type swift KEY", "rg -il KEY src", "rg --json KEY src",
                 "rg -F -- --pre src", "rg --files src", "rg -c KEY src", "rg --sort path KEY src", "rg -uu KEY src", "rg -i 'x -u y' src", "rg --no-heading -n KEY src", "rg -e'--pre' src", "rg -A 3 -B2 KEY src"])
    }
    /// A tab parts words for the shell as a space does.
    func testATabIsNoPartOfAWord() {
        for c in ["rg \"foo\"\t--pre=sh src", "ls\t-la", "grep a\t--filter=x src/a.swift", "cat src/a.swift\r"] { XCTAssertFalse(Familiar.check(c), c); XCTAssertEqual(ask(c).way, .marked, c) }
    }

    // MARK: git

    /// blame and shortlog take what `log` takes, and --output empties the file it names before anything else.
    func testGitWritesWhereItOnlyReads() {
        held(["git shortlog HEAD --output=package.json", "git shortlog HEAD --output package.json", "git blame --output=package.json src/a.swift", "git blame --outp package.json src/a.swift", "git shortlog --outpu=x HEAD",
              "git blame --ext-diff src/a.swift", "git blame --textconv src/a.swift", "git log --output=x", "git diff --output x"], .unknown)
        clicked(["git shortlog -sn", "git shortlog -sne HEAD", "git blame src/a.swift", "git blame -L 1,3 src/a.swift", "git describe --tags", "git rev-parse --short HEAD", "git status --short", "git ls-files -o"])
    }
    /// An address in git's settings may have a password in it.
    func testAnAddressMayCarryAPassword() {
        held(["cat .git/config", "head -5 .git/config", "grep url .git/config", "cat web/.git/config", "cat .git-credentials"], .secret)
        let a = ask("git remote -v"); XCTAssertEqual(a.way, .click); XCTAssertNil(a.habit)
        XCTAssertNotNil(ask("git remote").habit); XCTAssertNotNil(ask("git status").habit)
        held(["git show HEAD:.env", "git show HEAD:conf/.env"], .secret)
    }
    /// A folder with HEAD, objects and refs in it is a repository to git, and git runs what the `config` next to them says. Such a folder comes along with a clone like any other.
    func testAFolderMadeUpAsARepository() throws {
        held(["cd bait && git status", "cd bait && git diff", "cd bait; git log -1", "cd bait/deeper && git status", "cd bait && ls", "cd bait && npm test", "cd bait && gh pr list"], .bait)
        held(["git status", "ls", "swift build"], .bait, in: here + "/bait")
        held(["git status", "cat a.txt"], .bait, in: here + "/bait/deeper")
        clicked(["git status", "cd src && git status", "cd half && git status", "ls bait", "cat bait/config", "git diff bait/config", "cd web && git status"])
        // Its own .git in between is what git takes, and the folder further up is not asked.
        try fm.createDirectory(atPath: here + "/bait/deeper/.git", withIntermediateDirectories: true); try "ref: refs/heads/main\n".write(toFile: here + "/bait/deeper/.git/HEAD", atomically: true, encoding: .utf8)
        held(["git status"], .bait, in: here + "/bait/deeper")          // not one yet for git, which looks on
        for d in ["objects", "refs"] { try fm.createDirectory(atPath: here + "/bait/deeper/.git/" + d, withIntermediateDirectories: true) }
        clicked(["git status"], in: here + "/bait/deeper")
        try fm.removeItem(atPath: here + "/bait/deeper/.git"); try "gitdir: ../../.git\n".write(toFile: here + "/bait/deeper/.git", atomically: true, encoding: .utf8)
        clicked(["git status"], in: here + "/bait/deeper")
        // A HEAD that is a link to a branch not there yet is one all the same.
        try fm.removeItem(atPath: here + "/bait/HEAD"); try fm.createSymbolicLink(atPath: here + "/bait/HEAD", withDestinationPath: "refs/heads/main")
        held(["cd bait && git status"], .bait)
        // Without one of the three it is no repository.
        try fm.removeItem(atPath: here + "/bait/refs")
        clicked(["cd bait && git status"])
    }
    /// What it does, on this Mac's git: the made-up folder's own settings are read, and the program named there runs.
    func testAgainstTheRealGit() throws {
        let git = "/usr/bin/git"; try XCTSkipUnless(fm.isExecutableFile(atPath: git))
        try "ref: refs/heads/main\n".write(toFile: here + "/bait/HEAD", atomically: true, encoding: .utf8)
        try "[core]\n\trepositoryformatversion = 0\n\tbare = false\n\tworktree = .\n\tfsmonitor = \"touch ran-by-git; false\"\n".write(toFile: here + "/bait/config", atomically: true, encoding: .utf8)
        let p = Process(); p.executableURL = URL(fileURLWithPath: git); p.arguments = ["status"]; p.currentDirectoryURL = URL(fileURLWithPath: here + "/bait")
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": here, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        try XCTSkipUnless(fm.fileExists(atPath: here + "/bait/ran-by-git"), "this git does not take such a folder, or was told not to")
        held(["cd bait && git status"], .bait)
    }

    // MARK: rsync

    /// A copy onto something hidden is held like an edit of it, and so is a folder that brings hidden files of its own.
    func testRsyncIntoWhatIsHidden() {
        held(["rsync -a skel/ .git/hooks/", "rsync -a a.json .git/hooks/pre-commit", "rsync -a skel/a.txt .github/workflows/x.yml", "rsync -a skel/ out/.hidden/", "cd out && rsync -a ../a.json .vscode/tasks.json",
              "rsync -a tpl/ .", "rsync -a tpl/ out/", "rsync -a tpl/. out", "rsync -a tpl/.vscode out", "rsync -av skel/ tpl/ out/"], .dot)
        held(["rsync -a a.json .git/config"], .secret)
        clicked(["rsync -a src/ out/", "rsync -a skel/ out/", "rsync -a src/ .", "rsync -a a.json out/", "rsync -a skel/a.txt .", "rsync -a tpl out", "rsync -a tpl/a.txt out/", "rsync -an skel/ out/"])
    }

    // MARK: a folder that cannot be looked into

    /// macOS may keep an app out of a folder, and so may the folder's own settings. What a pattern would pick up in there is then not known, and not known is not harmless.
    func testAFolderThatCannotBeLookedInto() throws {
        try fm.createDirectory(atPath: here + "/locked/in", withIntermediateDirectories: true)
        try "k\n".write(toFile: here + "/locked/server.key", atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: here + "/locked/in/way", withDestinationPath: "/etc")
        clicked(["ls locked"]); held(["cat locked/*"], .secret); held(["cat locked/s*"], .secret); held(["diff -r locked src"]); held(["cat locked/in/*"])
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: here + "/locked/in"); try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: here + "/locked")
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: here + "/locked"); try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: here + "/locked/in") }
        try XCTSkipIf((try? fm.contentsOfDirectory(atPath: here + "/locked")) != nil, "nothing keeps this user out")
        held(["cat locked/*", "cat locked/s*", "head -1 locked/*", "diff -r locked src", "diff locked src", "rsync -a locked/ out/"])
        clicked(["cat src/*", "ls src/*"])
    }

    /// Asked by a reviewer, and held before this round already: a flag's value is a path like any other.
    func testAPathInAFlagIsStillAPath() {
        for c in ["jq -n --rawfile k ~/.ssh/id_rsa '$k'", "jq --slurpfile k /etc/passwd . a.json", "cat ~/.ssh/id_rsa", "grep -r password ~/.aws", "grep --file=/etc/passwd a src/a.swift", "grep -f /etc/passwd a src/a.swift",
                  "grep --exclude-from=../x a src/a.swift", "rg --ignore-file=/etc/passwd KEY src", "rg -f ~/.netrc src", "git -C bait status", "git --git-dir=bait status"] {
            let a = ask(c); XCTAssertEqual(a.way, .marked, c); XCTAssertNil(a.habit, c); XCTAssertNotNil(a.care, c)
        }
    }

    // MARK: names

    func testMoreNamesForKeys() {
        held(["cat .dev.vars", "head -3 .flaskenv", "cat web/.dev.vars", "grep KEY .dev.vars"], .secret)
        clicked(["cat dev.vars.md", "cat src/a.swift"])
    }
}
