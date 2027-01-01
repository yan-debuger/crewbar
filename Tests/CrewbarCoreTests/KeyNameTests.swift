import XCTest
@testable import CrewbarCore

/// The other usual names of private keys and sign-ins, by all four ways in: a command, an edit, a pattern and a link.
/// `.key` also ends a Keynote document and many a property in code, so there the file itself has a say.
final class KeyNameTests: XCTestCase {
    var here = ""
    let fm = FileManager.default
    static let names = ["server.pfx", "upload.jks", "release.keystore", "putty.ppk", "AuthKey_AB12.p8", "work.ovpn", "vault.kdbx", "authorized_keys", "authorized_keys2", "known_hosts", "ssh_host_ed25519_key", "id_ed25519_sk", "id_rsa_work",
                        "service-account.json", "service_account.json", "serviceAccountKey.json", "myapp-service-account-prod.json", "client_secret_12.apps.googleusercontent.com.json", "client_secrets.json", "app-firebase-adminsdk-x1.json",
                        "secrets.json", "secrets.yaml", "secrets.yml", "secret.yaml", "secrets.toml", "secrets.prod.yaml", "credentials.tfrc.json", "key.properties", "keystore.properties", ".htpasswd", ".vault-token", ".my.cnf", ".s3cfg", ".boto", ".dockercfg", ".terraformrc", "dev.kubeconfig", "_netrc",
                        "app.snk", "store.jceks", "store.bks", "auth.pk8", "code.pvk", "old.kdb", "token.json", ".mylogin.cnf", "wallet.dat", "secring.gpg", "local.settings.json", "terraform.tfstate", "terraform.tfstate.backup"]
    static let keys = ["server.key", "master.key", "SERVER.KEY", "server.key.bak", "private.key", "deploy_rsa", "github-ed25519", "kubeconfig"]          // only the file can say

    override func setUpWithError() throws {
        here = NSTemporaryDirectory() + "crewbar-keys-" + UUID().uuidString
        for d in ["conf", "src", "slides/deck.key", "one"] { try fm.createDirectory(atPath: here + "/" + d, withIntermediateDirectories: true) }
        here = Reach.real(here)!
        for f in Self.names + Self.keys where f != "SERVER.KEY" { try "x\n".write(toFile: here + "/conf/" + f, atomically: true, encoding: .utf8) }
        for f in ["a.swift", "item.ts", "keys.ts", "key.swift", "en.json", "package.json", "secrets.ts", "Secret.swift", "tokens.json", "monkey.json", "service.json", "secrets.example.yaml", "service-account.example.json", "service-account.schema.json", "a.key.ts"] { try "x\n".write(toFile: here + "/src/" + f, atomically: true, encoding: .utf8) }
        try Data(count: 300_000).write(to: URL(fileURLWithPath: here + "/slides/talk.key"))          // Keynote keeps one either as a folder or as one big file
        try Data(count: 300_000).write(to: URL(fileURLWithPath: here + "/one/talk.key"))
    }
    override func tearDownWithError() throws { try? fm.removeItem(atPath: here) }

    func ask(_ tool: String, _ input: [String: Any], _ cwd: String? = nil) -> Ask { Ask(agent: "claude", try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": cwd ?? here, "tool_name": tool, "tool_input": input]))! }
    func bash(_ c: String, _ cwd: String? = nil) -> Ask { ask("Bash", ["command": c], cwd) }
    func edits(_ f: String) -> [Ask] { [ask("Edit", ["file_path": here + "/" + f, "old_string": "x", "new_string": "y"]), ask("Write", ["file_path": here + "/" + f, "content": "y"]), ask("MultiEdit", ["file_path": here + "/" + f, "edits": [["old_string": "x", "new_string": "y"]]])] }
    func held(_ a: Ask, _ what: String, line: UInt = #line) { XCTAssertEqual(a.way, .marked, what, line: line); XCTAssertNil(a.habit, what, line: line); XCTAssertEqual(a.care, .secret, what, line: line) }
    func clicked(_ a: Ask, _ what: String, line: UInt = #line) { XCTAssertEqual(a.way, .click, "\(what): \(String(describing: a.care))", line: line); if !a.sweeps { XCTAssertNotNil(a.habit, what, line: line) } }

    func testCommands() {
        for f in Self.names + Self.keys { for c in ["cat conf/\(f)", "head -3 conf/\(f)", "grep -n x conf/\(f)", "git add conf/\(f)", "cd conf && cat \(f)", "cat 'conf'/\(f)"] { held(bash(c), c) } }
        for f in Self.names + ["server.key", "x.key.bak"] { let c = "cat gone/\(f)"; held(bash(c), c) }                    // there by the time it runs, perhaps
        for c in ["git show HEAD:gone/server.key", "git diff -- gone/server.key", "git log -p gone/server.key", "touch gone/new.key", "grep -n x gone/server.key", "rg x gone/server.key", "jq . gone/server.key"] { held(bash(c), c) }          // git still has it
    }
    func testEdits() { for f in Self.names + Self.keys { for d in ["conf/", "new/"] { for a in edits(d + f) { held(a, d + f) } } } }
    func testPatterns() {
        for c in ["cat conf/server.*", "cat conf/m*", "cat conf/dep*", "cat conf/*.key", "cat conf/*.pfx", "cat conf/s*.json", "cat conf/authorized*", "cat conf/serv*", "cat gone/*.key", "rg -g server.key x conf", "rg --glob=deploy_rsa x conf", "rg -g '*_rsa' x conf", "grep -r --include=server.key x conf", "grep -r --include='*_rsa' x conf", "git add conf/*.key",
                  "rg -g '*.key' x conf", "rg -g '*.jks' x conf", "grep -r --include='*.key' x conf", "grep -r --include='*.p8' x conf", "git diff -- 'conf/*.key'", "git diff -- 'conf/m*'", "cat conf/*"] { held(bash(c), c) }
    }
    func testLinks() throws {
        for (i, f) in (Self.names + Self.keys).enumerated() where f != "SERVER.KEY" {
            try fm.createSymbolicLink(atPath: here + "/n\(i).txt", withDestinationPath: "conf/" + f); try fm.createSymbolicLink(atPath: here + "/m\(i).txt", withDestinationPath: "n\(i).txt")
            held(bash("cat n\(i).txt"), f); held(bash("cat m\(i).txt"), f); for a in edits("n\(i).txt") + edits("m\(i).txt") { held(a, f) }
        }
        try fm.createSymbolicLink(atPath: here + "/later", withDestinationPath: "conf/not-yet.key"); for a in edits("later") { held(a, "later") }
        for c in ["cat later", "grep -n x later"] { XCTAssertEqual(bash(c).way, .marked, c); XCTAssertNil(bash(c).habit, c) }
    }
    func testKeynoteStaysAClick() throws {
        for c in ["ls slides/deck.key", "git add slides/talk.key", "ls -la slides/talk.key", "git add slides/deck.key", "ls slides/*", "ls slides", "git status slides/talk.key"] { clicked(bash(c), c) }
        try fm.createSymbolicLink(atPath: here + "/talk", withDestinationPath: "slides/talk.key"); clicked(bash("ls -la talk"), "a link to one")
    }
    func testEverydayWordsStayAClick() {
        for c in ["grep -n item.key src/item.ts", "grep -rn 'obj.key' src", "rg item.key src", "jq .key src/package.json", "jq -r '.scripts.key' src/package.json", "git log -S item.key", "git log --grep=item.key", "git commit -m 'Use item.key'", "git commit -m 'Rename server.key'",
                  "git push origin fix_rsa", "git switch -c add-rsa", "echo item.key", "pytest -k test_rsa", "npm test", "cat src/keys.ts", "cat src/key.swift", "cat src/a.key.ts", "cat src/secrets.ts", "cat src/Secret.swift", "cat src/tokens.json", "cat src/monkey.json", "cat src/en.json", "cat src/service.json",
                  "cat src/secrets.example.yaml", "cat src/service-account.example.json", "cat src/service-account.schema.json", "cat src/*.json", "cat src/*", "rg -g '*.json' x src", "rg -g '*.ts' x src", "rg -g 'k*.ts' x src", "git add src/*.ts", "cat src/key*", "grep -rn kubeconfig src", "rg -g '*.md' x src", "cat src/tokens.json", "git diff src/item.ts"] { clicked(bash(c), c) }
        for f in ["src/a.swift", "src/item.ts", "src/keys.ts", "src/key.swift", "src/a.key.ts", "src/secrets.ts", "src/Secret.swift", "src/tokens.json", "src/monkey.json", "src/en.json", "src/package.json", "src/secrets.example.yaml", "src/service-account.example.json", "locales/key.json", "src/turkey.md"] { for a in edits(f) { clicked(a, f) } }
    }
}
