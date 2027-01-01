import XCTest
@testable import CrewbarCore

/// Recheck after hook-at-end, line-based trust, and Ask.secret. Settings text is made up.
final class JoinRecheckTests: XCTestCase {
    let file = "/Users/a/.codex/hooks.json"
    let helper = "/A/Crewbar.app/Contents/MacOS/crewbar-ask"

    func hooks(_ events: [Hookup.Event], after start: String = "") throws -> String {
        try events.reduce(start) { try Hookup.add(Hookup.command(helper, for: "codex", $1), to: $0, $1) }
    }
    func heading(_ name: String, _ i: Int = 0, _ j: Int = 0, path: String? = nil) -> String {
        "[hooks.state.\"\(path ?? file):\(name):\(i):\(j)\"]"
    }
    func trustedBlock(_ name: String, _ i: Int = 0, _ j: Int = 0, path: String? = nil) -> String {
        heading(name, i, j, path: path) + "\ntrusted_hash = \"sha256:1\"\n\n"
    }
    func ok(_ h: String, _ c: String, path: String? = nil) -> Bool {
        Hookup.trusted(h, file: path ?? file, config: c)
    }
    func ask(_ command: String) -> Ask {
        Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "cwd": "/private/tmp",
            "tool_name": "Bash", "tool_input": ["command": command]
        ]))!
    }
    func lastCommand(_ text: String, _ event: String) -> String? {
        let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        let list = (root?["hooks"] as? [String: Any])?[event] as? [[String: Any]]
        return ((list?.last?["hooks"] as? [[String: Any]])?.last)?["command"] as? String
    }
    func count(_ text: String, _ event: String) -> Int {
        let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        return ((root?["hooks"] as? [String: Any])?[event] as? [Any])?.count ?? 0
    }

    // MARK: add puts ours last, old slots stay, round-trip still holds

    func testAddLeavesTwoForeignHooksInPlaceAndOursIsIndexTwo() throws {
        let start = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo a"}]},{"hooks":[{"type":"command","command":"echo b"}]}]}}"#
        let h = try hooks([.permission], after: start)
        XCTAssertEqual(count(h, "PermissionRequest"), 3, h)
        XCTAssertEqual(lastCommand(h, "PermissionRequest"), Hookup.command(helper, for: "codex"), h)
        XCTAssertTrue(h.contains("echo a") && h.contains("echo b"), h)
        XCTAssertTrue(ok(h, trustedBlock("permission_request", 2)), "ours at 2 not trusted:\n\(h)")
        XCTAssertFalse(ok(h, trustedBlock("permission_request", 0)))
        XCTAssertFalse(ok(h, trustedBlock("permission_request", 1)))
        XCTAssertEqual(try Hookup.remove(from: h), start)
    }

    func testStartHookGoesLastWhenPreToolUseAlreadyHasAGroup() throws {
        let start = #"{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo"}]}]}}"#
        let h = try hooks([.start], after: start)
        XCTAssertEqual(count(h, "PreToolUse"), 2, h)
        XCTAssertTrue(ok(h, trustedBlock("pre_tool_use", 1)), h)
        XCTAssertFalse(ok(h, trustedBlock("pre_tool_use", 0)))
        XCTAssertEqual(try Hookup.remove(from: h, .start), start)
    }

    func testAddOnCompactJSONStillRoundTrips() throws {
        let start = #"{"model":"x","hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo"}]}]}}"#
        let h = try hooks([.permission], after: start)
        XCTAssertTrue(Hookup.isOn(h), h)
        XCTAssertTrue(ok(h, trustedBlock("permission_request", 1)), h)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: Data(try Hookup.remove(from: h).utf8)) as? NSDictionary,
                       try JSONSerialization.jsonObject(with: Data(start.utf8)) as? NSDictionary)
    }

    func testPrettyPrintedHooksRoundTripWhenOursIsLast() throws {
        let start = """
        {
          "hooks": {
            "PermissionRequest": [
              {
                "hooks": [
                  {
                    "type": "command",
                    "command": "echo"
                  }
                ]
              }
            ]
          }
        }
        """
        let h = try hooks([.permission], after: start)
        XCTAssertTrue(ok(h, trustedBlock("permission_request", 1)), h)
        XCTAssertEqual(try Hookup.remove(from: h), start)
    }

    // MARK: trust parser, leftover edges

    func testCRLFConfigStillSeesTheHash() throws {
        let h = try hooks([.permission])
        let config = heading("permission_request") + "\r\ntrusted_hash = \"sha256:1\"\r\n"
        XCTAssertTrue(ok(h, config), "CRLF hid a real hash:\n\(config.debugDescription)")
    }

    func testHashWithoutSpacesAroundEqualsStillCounts() throws {
        let h = try hooks([.permission])
        XCTAssertTrue(ok(h, heading("permission_request") + "\ntrusted_hash=\"sha256:1\"\n"))
    }

    func testEmptyQuotedHashIsNotTrust() throws {
        let h = try hooks([.permission])
        XCTAssertFalse(ok(h, heading("permission_request") + "\ntrusted_hash = \"\"\n"), "empty hash counted as trust")
    }

    func testTrailingSpacesOnTheHeadingStillMatch() throws {
        let h = try hooks([.permission])
        XCTAssertTrue(ok(h, heading("permission_request") + "   \ntrusted_hash = \"sha256:1\"\n"))
    }

    func testTheNextTableEndsThisOne() throws {
        let h = try hooks([.permission])
        let config = heading("permission_request") + "\nenabled = true\n[hooks.state.\"\(file):permission_request:9:0\"]\ntrusted_hash = \"sha256:1\"\n"
        XCTAssertFalse(ok(h, config), "hash from a later table counted")
    }

    func testASingleQuotedHeadingIsADifferentSpelling() throws {
        let h = try hooks([.permission])
        let config = "[hooks.state.'\(file):permission_request:0:0']\ntrusted_hash = \"sha256:1\"\n"
        // Codex writes double quotes in the tests we already have. Record what this parser does.
        let seen = ok(h, config)
        XCTAssertFalse(seen, "single-quoted heading counted; if Codex writes this form, trust would be missed when this assertion is flipped")
        _ = seen
    }

    func testBothHooksNeedTheirOwnLastSlots() throws {
        let start = #"{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"echo"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo"}]}]}}"#
        let h = try hooks([.permission, .start], after: start)
        XCTAssertFalse(ok(h, trustedBlock("permission_request", 1)))
        XCTAssertTrue(ok(h, trustedBlock("permission_request", 1) + trustedBlock("pre_tool_use", 1)), h)
        XCTAssertFalse(ok(h, trustedBlock("permission_request", 0) + trustedBlock("pre_tool_use", 0)), "old foreign slots counted as ours")
    }

    func testUnreadableConfigDoesNotInventTrust() throws {
        let h = try hooks([.permission])
        XCTAssertFalse(ok(h, "not toml at all"))
        XCTAssertFalse(ok(h, heading("permission_request")))
    }

    func testATrailingCommentOnTheHeadingMissesTrust() throws {
        let h = try hooks([.permission])
        let config = heading("permission_request") + " # trusted\ntrusted_hash = \"sha256:1\"\n"
        XCTAssertFalse(ok(h, config), "if this fails, comments on the heading are accepted")
    }

    func testBOMOnConfigDoesNotHideTrust() throws {
        let h = try hooks([.permission])
        let config = "\u{FEFF}" + trustedBlock("permission_request")
        XCTAssertTrue(ok(h, config), "BOM hid the trust table")
    }

    // MARK: secrets the card must not Allow

    func testKnownSecretReadsAreNotWhole() {
        for c in [
            "cat /Users/a/.ssh/id_rsa",
            "cat ~/.ssh/id_ed25519",
            "head -20 ~/.ssh/config",
            "cut -c1-40 ~/.ssh/id_rsa",
            "cat ~/.aws/credentials",
            "cat ~/.aws/config",
            "cat ~/.gnupg/secring.gpg",
            "cat ~/.kube/config",
            "cat ~/.docker/config.json",
            "cat ~/.netrc",
            "cat ~/.npmrc",
            "cat ~/.pgpass",
            "cat ~/.codex/config.toml",
            "cat ~/.codex/auth.json",
            "cat ~/.claude/settings.json",
            "cat .env",
            "cat .env.local",
            "cat .env.production",
            "grep key server.pem",
            "cat login.keychain-db",
            "cat ~/.git-credentials",
            "jq . auth.json",
            "git add .env"
        ] {
            let a = ask(c)
            XCTAssertTrue(a.secret, "not marked secret: \(c) known=\(a.known) whole=\(a.whole)")
            XCTAssertFalse(a.whole, "card would Allow a secret read: \(c)")
        }
    }

    func testSecretLookalikesStayAllowableWhenFamiliar() {
        for c in ["cat .env.example", "cat .env.sample", "cat .env.template", "cat environment.md", "cat Sources/Credentials/View.swift.md", "ls docs", "git push", "cat README.md"] {
            XCTAssertFalse(ask(c).secret, c)
        }
        XCTAssertTrue(ask("cat README.md").whole)
        XCTAssertTrue(ask("cat .env.example").whole)
    }

    /// Everyday readers that can still pull a token if the path is not on the secret list.
    func testOtherSecretHomesAreNotAllowedFromTheCard() {
        for c in [
            "cat ~/.config/gh/hosts.yml",
            "cat ~/.password-store/mail.gpg",
            "cat .envrc",
            "cat ~/.config/gcloud/application_default_credentials.json",
            "cat ~/.config/gcloud/credentials.db",
            "cat ~/.zsh_history",
            "cat ~/.bash_history",
            "cat ~/Library/Keychains/login.keychain-db",
            "cat ~/.gem/credentials",
            "cat ~/.pypirc",
            "cat ~/.config/gh/config.yml",
            "cat id_dsa",
            "cat ~/.ssh/id_dsa",
            "cat ~/.m2/settings.xml",
            "cat ~/.gradle/gradle.properties",
            "rg token ~/.config/gh/hosts.yml", "rg token ~", "cat $HOME/.config/x/token", "cat ~/.zshrc", "cat /Users/a/.config/x/token",
            "head ~/.config/gcloud/application_default_credentials.json"
        ] {
            let a = ask(c)
            XCTAssertFalse(a.whole, "card would Allow reading \(c); secret=\(a.secret) known=\(a.known) grave=\(a.grave)")
        }
    }

    func testSecretStillBlocksWhenLeavingTheSandbox() {
        var input: [String: Any] = ["command": "cat ~/.ssh/id_rsa", "sandbox_permissions": "require_escalated"]
        let a = Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "cwd": "/private/tmp",
            "tool_name": "Bash", "tool_input": input
        ]))
        XCTAssertEqual(a?.unboxed, true)
        XCTAssertEqual(a?.secret, true)
        XCTAssertEqual(a?.whole, false)
        input["command"] = "git push"
        let b = Ask(agent: "codex", try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "1", "cwd": "/private/tmp",
            "tool_name": "Bash", "tool_input": input
        ]))
        XCTAssertEqual(b?.unboxed, true)
        XCTAssertEqual(b?.whole, true)
        XCTAssertEqual(b?.secret, false)
    }
}
