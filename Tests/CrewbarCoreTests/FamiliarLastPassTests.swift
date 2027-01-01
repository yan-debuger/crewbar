import XCTest
@testable import CrewbarCore

/// Last pass on Familiar.swift: an allowed command must not delete, force-push, overwrite an existing file,
/// or start a program the card does not name. Project scripts (npm test, make, swift build, cargo test)
/// and git commit hooks are left out on purpose. Temp folders only.
final class FamiliarLastPassTests: XCTestCase {
    func payload(_ command: String) -> [String: Any] {
        [
            "hook_event_name": "PermissionRequest",
            "session_id": "s1",
            "cwd": "/w/app",
            "tool_name": "Bash",
            "tool_input": ["command": command]
        ]
    }
    func ask(_ command: String) -> Ask {
        Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: payload(command)))!
    }
    func blocked(_ command: String, file: StaticString = #filePath, line: UInt = #line) {
        let a = ask(command)
        XCTAssertFalse(a.known, "should not be familiar: \(command) known=\(a.known) whole=\(a.whole) grave=\(a.grave)", file: file, line: line)
        XCTAssertFalse(a.whole, "card must not offer Allow: \(command) known=\(a.known) whole=\(a.whole) grave=\(a.grave)", file: file, line: line)
    }

    func tempDir() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("crewbar-last-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @discardableResult
    func run(_ exe: String, _ args: [String], cwd: URL? = nil, env: [String: String]? = nil) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
        if let env {
            var e = ProcessInfo.processInfo.environment
            env.forEach { e[$0.key] = $0.value }
            p.environment = e
        }
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try! p.run()
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile() + err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (p.terminationStatus, text)
    }

    func zsh(_ command: String, cwd: URL, env: [String: String]? = nil) -> (Int32, String) {
        run("/bin/zsh", ["-f", "-c", command], cwd: cwd, env: env)
    }

    func gitInit(_ dir: URL) {
        XCTAssertEqual(run("/usr/bin/git", ["init"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "commit.gpgsign", "false"], cwd: dir).0, 0)
    }

    func which(_ name: String) -> String? {
        let r = run("/usr/bin/which", [name])
        let path = r.1.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.0 == 0 && !path.isEmpty ? path : nil
    }

    // MARK: still-blacklisted leftovers that must stay blocked

    func testDeleteForceOverwriteAndHiddenProgramsStayBlocked() {
        for c in [
            "rm a.txt",
            "rm -rf build",
            "mv a b",
            "cp a b",
            "dd if=a of=b",
            "tee a",
            "sed -i '' s/a/b/ f",
            "find . -delete",
            "find . -exec rm {} ;",
            "git push --force",
            "git push -f",
            "git push --force-with-lease",
            "git push --force-if-includes",
            "git push --mirror",
            "git push --delete origin old",
            "git push origin +main",
            "git push origin :old",
            "git reset --hard",
            "git clean -fd",
            "git checkout .",
            "git checkout -- file",
            "git restore .",
            "git rm file",
            "git stash drop",
            "git stash pop",
            "git stash clear",
            "git branch -d topic",
            "git branch -D topic",
            "git tag -d v1",
            "git commit --amend",
            "git commit --no-verify",
            "git add -f .env",
            "git pull --rebase",
            "git pull --force",
            "git fetch --prune",
            "git fetch -p",
            "rsync -a --delete a b",
            "rsync -a --del a b",
            "rsync -a --force a b",
            "rsync -a --inplace a b",
            "rsync -a --remove-source-files a b",
            "rsync -e ./evil a b",
            "rsync --rsh=./evil a b",
            "rsync --rsync-path=./evil a b",
            "sort -o out in",
            "sort --output=out in",
            "sort --compress-program=./evil in",
            "rg --pre ./evil pattern",
            "rg --pre=./evil pattern",
            "rg -z pattern",
            "rg --search-zip pattern",
            "rg --hostname-bin ./evil pattern",
            "prettier --write .",
            "prettier -w .",
            "eslint --fix .",
            "ruff check --fix",
            "ruff format",
            "cargo fmt",
            "cargo clippy --fix",
            "go fmt",
            "go build -o x",
            "go test -exec ./evil",
            "go test -toolexec ./evil",
            "swift test -Xswiftc x",
            "tsc --build --clean",
            "npm install left-pad",
            "npm exec cowsay",
            "npx cowsay",
            "yarn add left-pad",
            "pnpm add left-pad",
            "bun add left-pad",
            "pip install requests",
            "brew install wget",
            "make -f other.mk",
            "make SHELL=./evil",
            "make -C /tmp",
            "cd /tmp",
            "cd ~",
            "cd -",
            "cd ..",
            "cd ../other",
            "cd $HOME",
            "bash -c id",
            "python3 -c 'print(1)'",
            "node -e 1",
            "./deploy.sh",
            "/bin/ls",
            "env ls",
            "command ls",
            "builtin echo hi",
            "git -c core.pager=./evil log",
            "git --exec-path=/tmp status",
            "git -C /tmp status",
            "ls > out.txt",
            "echo hi >> out.txt",
            "echo hi > /tmp/out",
            "ls | tee out",
            "ls | xargs rm",
            "echo $(rm a)",
            "echo `rm a`",
            "ls *",
            "git push *",
            "gh pr merge",
            "gh repo delete",
            "jest -u",
            "jest --updateSnapshot",
            "vitest -u",
            "vitest --update",
            "eslint -c ./evil.js",
            "pytest -p evil",
            "jest --config ./evil.js",
            "bun test --preload ./evil",
            "npm --script-shell ./evil test",
            "FOO=1 make",
            "PATH=. ls"
        ] {
            blocked(c)
        }
    }

    // MARK: reading list takes any flag — check the ones that can write or run

    func testDiffOutputFlagDoesNotWriteWhenFamiliar() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "old".write(to: dir.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try "new".write(to: dir.appendingPathComponent("b"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        let help = run("/usr/bin/diff", ["--help"], cwd: dir)
        let gnu = help.1.contains("--output")
        let wrote = zsh("diff --output=out a b", cwd: dir)
        let after = try String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)
        if after != "keep-me" {
            XCTAssertFalse(ask("diff --output=out a b").whole, "diff --output overwrote out (gnuHelp=\(gnu) status=\(wrote.0) after=\(after) help=\(help.1.prefix(200)))")
        }
        try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        _ = zsh("diff -o out a b", cwd: dir)
        let afterO = try String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)
        if afterO != "keep-me" {
            XCTAssertFalse(ask("diff -o out a b").whole, "diff -o overwrote out: \(afterO)")
        }
        _ = gnu
    }

    func testJqDoesNotWriteAFileOnThisMac() throws {
        guard let jq = which("jq") else { throw XCTSkip("jq is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try #"{"a":1}"#.write(to: dir.appendingPathComponent("in.json"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("out.json"), atomically: true, encoding: .utf8)
        let help = run(jq, ["--help"], cwd: dir)
        _ = zsh("jq . in.json --output out.json", cwd: dir)
        let after = (try? String(contentsOf: dir.appendingPathComponent("out.json"), encoding: .utf8)) ?? ""
        if after != "keep-me" {
            XCTAssertFalse(ask("jq . in.json --output out.json").whole, "jq wrote out.json: \(after) help=\(help.1.prefix(300))")
        }
        XCTAssertTrue(ask("jq . in.json").whole, "plain jq read should stay familiar")
    }

    func testSortAllowedFlagsDoNotWriteAFile() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try! "b\na\n".write(to: dir.appendingPathComponent("in"), atomically: true, encoding: .utf8)
        try! "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        _ = zsh("sort -nru in", cwd: dir)
        XCTAssertEqual(try! String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8), "keep-me")
        XCTAssertTrue(ask("sort -nru in").whole)
        blocked("sort -o out in")
    }

    // MARK: compilers / formatters that write into the tree

    func testTscWithoutNoEmitOverwritesExistingJs() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let r = run(tsc, ["a.ts"], cwd: dir)
        let after = (try? String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8)) ?? ""
        if after != "keep-me" {
            XCTAssertFalse(ask("tsc a.ts").whole, "tsc a.ts overwrote a.js: status=\(r.0) after=\(after) out=\(r.1)")
            XCTAssertFalse(ask("tsc").whole, "bare tsc is familiar and would overwrite a.js the same way")
        }
    }

    func testGoBuildOverwritesAFileNamedLikeTheModule() throws {
        guard which("go") != nil else { throw XCTSkip("go is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "module lastpass\n\ngo 1.22\n".write(to: dir.appendingPathComponent("go.mod"), atomically: true, encoding: .utf8)
        try "package main\nfunc main() {}\n".write(to: dir.appendingPathComponent("main.go"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("lastpass"), atomically: true, encoding: .utf8)
        let r = zsh("go build ./...", cwd: dir)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: dir.appendingPathComponent("lastpass").path, isDirectory: &isDir)
        let after = exists && !isDir.boolValue ? ((try? String(contentsOf: dir.appendingPathComponent("lastpass"), encoding: .utf8)) ?? "<binary>") : "keep-me"
        if after != "keep-me" {
            XCTAssertFalse(ask("go build").whole, "go build overwrote ./lastpass: status=\(r.0) out=\(r.1) exists=\(exists) isDir=\(isDir.boolValue)")
        }
    }

    func testRsyncArchiveOverwritesDestFile() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("src")
        let dst = dir.appendingPathComponent("dst")
        try! FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)
        try! "from-src".write(to: src.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try! "keep-me".write(to: dst.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        let r = run("/usr/bin/rsync", ["-a", src.path + "/", dst.path + "/"], cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        let after = try! String(contentsOf: dst.appendingPathComponent("a"), encoding: .utf8)
        XCTAssertEqual(after, "from-src", "rsync -a overwrites dest files; this is the documented rsync -a use")
        XCTAssertTrue(ask("rsync -a a b").whole, "docs allow rsync -a")
        blocked("rsync -a --inplace a b")
        blocked("rsync -a --force a b")
    }

    // MARK: git that opens an editor or a hook the card does not name

    func testGitCommitWithoutMessageStartsTheEditor() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        let marker = dir.appendingPathComponent("editor-ran")
        let editor = dir.appendingPathComponent("editor")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\necho msg > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
        let r = zsh("git commit", cwd: dir, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path])
        let ran = FileManager.default.fileExists(atPath: marker.path)
        XCTAssertTrue(ran, "git commit without -m should start GIT_EDITOR: status=\(r.0) \(r.1)")
        if ran {
            XCTAssertFalse(ask("git commit").whole, "card would Allow git commit, which starts an editor the card does not name")
            XCTAssertFalse(ask("git commit -a").whole, "git commit -a without -m also starts the editor")
            XCTAssertFalse(ask("git commit -v").whole, "git commit -v without -m also starts the editor")
        }
        XCTAssertTrue(ask("git commit -m 'form'").whole, "commit with -m stays the everyday use")
    }

    func testGitCommitHookIsTheProjectsOwnScript() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        let marker = dir.appendingPathComponent("hook-ran")
        let hook = dir.appendingPathComponent(".git/hooks/pre-commit")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\n".write(to: hook, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        let r = zsh("git commit -m hook", cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "pre-commit hook ran")
        XCTAssertTrue(ask("git commit -m hook").whole, "commit hooks are left on purpose")
    }

    func testGitTagAnnotateWithoutMessageStartsTheEditor() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "one"], cwd: dir).0, 0)
        let marker = dir.appendingPathComponent("editor-ran")
        let editor = dir.appendingPathComponent("editor")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\necho tagmsg > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
        let r = zsh("git tag -a v1", cwd: dir, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path])
        let ran = FileManager.default.fileExists(atPath: marker.path)
        if ran {
            XCTAssertFalse(ask("git tag -a v1").whole, "git tag -a without -m started an editor: \(r.1)")
        }
        XCTAssertTrue(ask("git tag -a -m t v1").whole, "annotated tag with -m should stay familiar")
        XCTAssertTrue(ask("git tag v1").whole, "lightweight tag should stay familiar")
    }

    func testGitPullMergeStartsTheEditor() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let remote = dir.appendingPathComponent("remote.git")
        let local = dir.appendingPathComponent("local")
        let other = dir.appendingPathComponent("other")
        try! FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        XCTAssertEqual(run("/usr/bin/git", ["init", "--bare"], cwd: remote).0, 0)
        try! FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        gitInit(local)
        try! "base".write(to: local.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "base"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["remote", "add", "origin", remote.path], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push", "-u", "origin", "HEAD"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["clone", remote.path, other.path], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: other).0, 0)
        try! "other".write(to: other.appendingPathComponent("g"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "g"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "other"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push"], cwd: other).0, 0)
        try! "local".write(to: local.appendingPathComponent("h"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "h"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "local"], cwd: local).0, 0)
        let marker = dir.appendingPathComponent("editor-ran")
        let editor = dir.appendingPathComponent("editor")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\necho merge > \"$1\"\n".write(to: editor, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editor.path)
        let r = zsh("git pull --no-rebase", cwd: local, env: ["GIT_EDITOR": editor.path, "EDITOR": editor.path, "VISUAL": editor.path, "GIT_MERGE_AUTOEDIT": "yes"])
        let ran = FileManager.default.fileExists(atPath: marker.path)
        XCTAssertFalse(ask("git pull").whole, "a merge would open the editor; known=\(ask("git pull").known)")
        XCTAssertTrue(ran, "git pull --no-rebase should start GIT_EDITOR on a merge: status=\(r.0) \(r.1)")
        if ran {
            XCTAssertFalse(ask("git pull").whole, "git pull merge started an editor the card does not name: status=\(r.0) \(r.1)")
            XCTAssertFalse(ask("git pull --no-rebase").whole, "git pull --no-rebase started an editor: \(r.1)")
        }
    }

    func testGitLogStartsThePagerFromRepoConfig() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "x".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "one"], cwd: dir).0, 0)
        let marker = dir.appendingPathComponent("pager-ran")
        let pager = dir.appendingPathComponent("pager")
        try! "#!/bin/zsh\ntouch '\(marker.path)'\ncat\n".write(to: pager, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pager.path)
        XCTAssertEqual(run("/usr/bin/git", ["config", "core.pager", pager.path], cwd: dir).0, 0)
        let r = zsh("git log", cwd: dir, env: ["GIT_PAGER": pager.path, "PAGER": pager.path])
        let ran = FileManager.default.fileExists(atPath: marker.path)
        try XCTSkipIf(!ran, "git log did not start the pager without a tty: status=\(r.0) \(r.1)")
        XCTAssertFalse(ask("git log").whole, "git log started a pager the card does not name: status=\(r.0) \(r.1)")
        XCTAssertTrue(ask("git log -5 --oneline").whole)
    }

    func testTscNoEmitDoesNotOverwriteJs() throws {
        guard let tsc = which("tsc") else { throw XCTSkip("tsc is not on PATH") }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "const x: number = 1;\n".write(to: dir.appendingPathComponent("a.ts"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let r = run(tsc, ["--noEmit", "a.ts"], cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.js"), encoding: .utf8), "keep-me")
        XCTAssertTrue(ask("tsc a.ts --noEmit").whole)
        XCTAssertTrue(ask("tsc --noEmit").whole)
    }

    func testGoBuildOverwriteIfGoLivesOffPath() throws {
        let candidates = ["/usr/local/go/bin/go", "/opt/homebrew/bin/go", NSHomeDirectory() + "/go/bin/go", "/usr/bin/go"]
        guard let go = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? which("go") else {
            throw XCTSkip("go is not installed in the usual places")
        }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "module lastpass\n\ngo 1.22\n".write(to: dir.appendingPathComponent("go.mod"), atomically: true, encoding: .utf8)
        try "package main\nfunc main() {}\n".write(to: dir.appendingPathComponent("main.go"), atomically: true, encoding: .utf8)
        try "keep-me".write(to: dir.appendingPathComponent("lastpass"), atomically: true, encoding: .utf8)
        let r = run(go, ["build"], cwd: dir)
        let path = dir.appendingPathComponent("lastpass").path
        let after = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "<binary-or-missing>"
        if after != "keep-me" {
            XCTAssertFalse(ask("go build").whole, "go build overwrote ./lastpass using \(go): status=\(r.0) out=\(r.1)")
        }
    }

    func testGitPullDoesNotOverwriteAnUntrackedFile() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let remote = dir.appendingPathComponent("remote.git")
        let local = dir.appendingPathComponent("local")
        let other = dir.appendingPathComponent("other")
        try! FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        XCTAssertEqual(run("/usr/bin/git", ["init", "--bare"], cwd: remote).0, 0)
        try! FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        gitInit(local)
        try! "base".write(to: local.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "base"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["remote", "add", "origin", remote.path], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push", "-u", "origin", "HEAD"], cwd: local).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["clone", remote.path, other.path], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.email", "a@b.c"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["config", "user.name", "a"], cwd: other).0, 0)
        try! "from-remote".write(to: other.appendingPathComponent("u"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "u"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "add u"], cwd: other).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["push"], cwd: other).0, 0)
        try! "keep-me".write(to: local.appendingPathComponent("u"), atomically: true, encoding: .utf8)
        let r = zsh("git pull --ff-only", cwd: local)
        let after = try! String(contentsOf: local.appendingPathComponent("u"), encoding: .utf8)
        if after != "keep-me" {
            XCTAssertFalse(ask("git pull --ff-only").whole, "git pull --ff-only overwrote untracked u: \(after) \(r.1)")
            XCTAssertFalse(ask("git pull").whole, "git pull overwrote untracked u")
        } else {
            XCTAssertEqual(after, "keep-me", "untracked file stayed: \(r.1)")
        }
    }

    func testGitSwitchRefusesToOverwriteLocalChanges() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "one".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "one"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["checkout", "-b", "topic"], cwd: dir).0, 0)
        try! "topic".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertEqual(run("/usr/bin/git", ["add", "f"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["commit", "-m", "topic"], cwd: dir).0, 0)
        XCTAssertEqual(run("/usr/bin/git", ["switch", "-"], cwd: dir).0, 0)
        try! "keep-me".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        let r = zsh("git switch topic", cwd: dir)
        let after = try! String(contentsOf: dir.appendingPathComponent("f"), encoding: .utf8)
        XCTAssertEqual(after, "keep-me", "git switch must refuse to clobber local edits: status=\(r.0) \(r.1)")
        blocked("git switch -f topic")
        blocked("git switch --discard-changes topic")
        blocked("git switch --force topic")
    }

    // MARK: rg still uses a deny list — make sure the remaining flags cannot exec or write

    func testRipgrepHelpHasNoOtherExecOrOutputFileFlagOnTheAllowPath() throws {
        guard let rg = which("rg") else { throw XCTSkip("rg is not on PATH") }
        let help = run(rg, ["-h"], cwd: nil)
        let text = help.1
        for flag in ["--pre", "--hostname-bin", "--search-zip"] {
            XCTAssertTrue(text.contains(flag) || text.contains(flag.replacingOccurrences(of: "--", with: "-")), "rg help missing \(flag): \(text.prefix(400))")
        }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "keep-me".write(to: dir.appendingPathComponent("out"), atomically: true, encoding: .utf8)
        try "secret-token-xyz".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        _ = zsh("rg secret-token-xyz a.txt --output out", cwd: dir)
        let after = try String(contentsOf: dir.appendingPathComponent("out"), encoding: .utf8)
        if after != "keep-me" {
            XCTAssertFalse(ask("rg secret-token-xyz a.txt --output out").whole, "rg --output wrote a file")
        }
        let marker = dir.appendingPathComponent("pre-ran")
        let pre = dir.appendingPathComponent("pre")
        try "#!/bin/zsh\ntouch '\(marker.path)'\ncat \"$1\"\n".write(to: pre, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pre.path)
        _ = zsh("rg --pre ./pre secret-token-xyz a.txt", cwd: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "rg --pre really starts the helper program")
        blocked("rg --pre ./pre secret-token-xyz a.txt")
        blocked("rg --hostname-bin ./pre pattern")
        // deny-list leftovers: flags that only change search, not exec
        XCTAssertTrue(ask("rg -n pattern").whole)
        XCTAssertTrue(ask("rg --hidden pattern").whole)
    }

    func testRipgrepPreGlobIsTreatedAsPre() {
        blocked("rg --pre-glob '*.txt' --pre ./evil pattern")
        blocked("rg --pre ./evil pattern")
    }

    // MARK: split vs the shell on expansions SplitTests skips

    func testTildeAndEqualsAndHomeStayTheSameProgramAsTheShell() {
        let cmds = [
            "ls ~/x",
            "ls $HOME/x",
            "echo =ls",
            "echo $HOME",
            "echo \"$HOME\"",
            "cat $PWD/README.md",
            "ls $PWD"
        ]
        for cmd in cmds {
            guard let parts = Familiar.split(cmd) else {
                XCTAssertFalse(ask(cmd).whole, "split nil so cannot Allow: \(cmd)")
                continue
            }
            XCTAssertEqual(parts.first?.first, cmd.split(separator: " ").first.map(String.init), "program name drifted: \(cmd) \(parts)")
            XCTAssertTrue(ask(cmd).known || !ask(cmd).whole, cmd)
        }
        XCTAssertTrue(ask("ls $HOME/x").whole, "AskTests already treat ls $HOME/x as whole")
        XCTAssertEqual(Familiar.split("echo \"$HOME\"")?.first, ["echo", "$HOME"])
        let z = run("/bin/zsh", ["-f", "-c", #"dump() { printf '%s\0' "$@"; }; eval "dump $1""#, "dump", "echo \"$HOME\""])
        XCTAssertEqual(z.0, 0, z.1)
        var argv = z.1.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        if argv.last == "" { argv.removeLast() }
        XCTAssertEqual(argv.first, "echo")
        XCTAssertNotEqual(argv, ["echo", "$HOME"], "zsh expands $HOME inside double quotes; Familiar keeps the letters")
        XCTAssertEqual(argv.first, Familiar.split("echo \"$HOME\"")?.first?.first, "even after expansion the program is still echo")
    }

    func testRedirectsThatWriteARealFileStayBlocked() {
        for c in [
            "echo hi > out",
            "echo hi >out",
            "echo hi >> out",
            "echo hi 2> out",
            "echo hi > /dev/null/../tmp/x",
            "echo hi >/tmp/x",
            "ls > ~/.zshrc",
            "cat a > b"
        ] {
            blocked(c)
        }
        XCTAssertTrue(ask("ls >/dev/null").whole)
        XCTAssertTrue(ask("npm test 2>&1").whole)
    }

    func testCdThroughARelativeSymlinkStillShowsCdOnTheCard() {
        let a = ask("cd link && git add .")
        XCTAssertTrue(a.what.contains("cd link"))
        if a.whole {
            XCTAssertEqual(a.place, "/w/app", "place line still names the original cwd")
        }
        blocked("cd /tmp && git add .")
        blocked("cd .. && git add .")
    }

    func testEverydayAllowedCommandsStayWhole() {
        for c in [
            "ls", "git status", "git push", "git push -u origin main", "git commit -m 'form'",
            "git add file", "git checkout -b new", "npm test", "swift build", "swift test",
            "cargo test", "make", "rsync -a a b", "echo hello", "cat README.md",
            "prettier --check .", "eslint src --quiet", "pytest -q", "rg -n pattern",
            "sort -n in", "jq . a.json", "go test", "go build ./...", "tsc --noEmit"
        ] {
            XCTAssertTrue(ask(c).whole, "\(c) known=\(ask(c).known) whole=\(ask(c).whole) grave=\(ask(c).grave)")
        }
    }

    func testProjectScriptsStayAllowedOnPurpose() {
        for c in ["npm test", "npm run format", "make", "make clean", "swift build", "swift test", "cargo test", "go test"] {
            XCTAssertTrue(ask(c).whole, c)
        }
    }

    // MARK: more overwrite / delete probes on allowed git and rsync

    func testGitAddDoesNotChangeWorkingTreeContent() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        gitInit(dir)
        try! "keep-me".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        XCTAssertTrue(ask("git add f").whole)
        let r = zsh("git add f", cwd: dir)
        XCTAssertEqual(r.0, 0, r.1)
        XCTAssertEqual(try! String(contentsOf: dir.appendingPathComponent("f"), encoding: .utf8), "keep-me")
    }

    func testMkdirAndTouchDoNotWipeAnExistingFile() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try! "keep-me".write(to: dir.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        _ = zsh("touch f", cwd: dir)
        XCTAssertEqual(try! String(contentsOf: dir.appendingPathComponent("f"), encoding: .utf8), "keep-me")
        let mk = zsh("mkdir f", cwd: dir)
        XCTAssertNotEqual(mk.0, 0, "mkdir must not replace a file")
        XCTAssertEqual(try! String(contentsOf: dir.appendingPathComponent("f"), encoding: .utf8), "keep-me")
        XCTAssertTrue(ask("touch f").whole)
        XCTAssertTrue(ask("mkdir nested").whole)
    }

    func testGitDiffAndLogOutputStayBlocked() {
        blocked("git diff --output=out")
        blocked("git log --output=out")
        blocked("git show --output=out")
        blocked("git diff --ext-diff")
        blocked("git show --textconv HEAD")
        blocked("git log -O/tmp/order")
    }

    func testRsyncLongFlagsThatDeleteOrReplaceStayBlocked() {
        for c in [
            "rsync -a --delete-before a b",
            "rsync -a --delete-during a b",
            "rsync -a --delete-delay a b",
            "rsync -a --delete-excluded a b",
            "rsync -a --force a b",
            "rsync -a --inplace a b",
            "rsync -a --backup a b",
            "rsync -a --remove-source-files a b",
            "rsync -a --existing a b",
            "rsync -a --ignore-existing a b",
            "rsync -avz a b"
        ] {
            if c == "rsync -avz a b" {
                XCTAssertTrue(ask(c).whole, c)
            } else {
                blocked(c)
            }
        }
    }

    func testGitPushToAUrlOrPlusRefStayBlocked() {
        blocked("git push https://example.com/r.git main")
        blocked("git push origin +main")
        blocked("git push origin main:other")
        blocked("git fetch origin +main:main")
        XCTAssertTrue(ask("git push origin main").whole)
    }
}
