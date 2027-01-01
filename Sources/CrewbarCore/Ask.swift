import Foundation

/// A permission somebody is waiting for, in the words of the PermissionRequest hook that Claude Code and Codex share. Others may use the same.
public struct Ask: Equatable, Identifiable {
    public var id = UUID()
    public var agent, session, folder, what: String
    public var why: String?
    public var whole: Bool                                     // everything that would be allowed is in `what`, so it can be answered here
    public var name: String?                                   // what a script calls itself
    public var harm: Harm?                                     // what makes it grave, so the card can say which
    public var grave = false                                   // cannot be undone, or fetches what it runs
    public var known = true                                    // only programs we recognise
    public var place: String                                   // the folder it happens in
    public var from: String?                                   // the program that asked, as macOS knows it
    public var kind: Kind
    public var lasting = false                                 // goes on running in the background
    public var linked = false                                  // a name in it is a link that leads out of the folder
    public var unboxed = false                                 // asks to run outside the agent's sandbox
    public var home: URL?                                      // the app it was asked in: the agent's own, or a terminal
    public var tty: String?                                    // the terminal it was asked in, to find the tab by
    public var sweeps = false                                  // goes through whole folders, whatever is in them
    public var secret = false                                  // reads where passwords and keys are kept
    public var buries = false                                  // copies onto something hidden, or brings hidden files along
    public var here: Bool?                                     // a file to be changed ends up in the folder, hidden or not; nil when that cannot be told
    public var bait = false                                    // runs in a folder made up to pass for a repository, whose settings git would follow
    public var shown: [Line] = []                              // all of what a yes would allow, with nothing in it out of sight. Empty when that is more than a card holds
    public var care: Care?                                     // why a yes takes a moment's pressure. Nil when a click will do
    public var spared = 0                                      // how many of its kind went through unasked, when this one is asked all the same
    public var sort: String?                                   // what kind of thing this is, for those a click allows: the same kind, allowed often enough, is no longer asked
    public enum Kind: Equatable { case command, page, other(String) }
    public enum Care: Equatable { case grave, secret, hidden, unknown, linked, more, long, outside, dot, away, tool, unboxed, bait }
    /// It runs what cannot be read here, it loses something for good, or it runs as the administrator.
    public enum Harm: Equatable { case unseen, lost, root }
    public enum Way: Equatable { case click, marked, there }
    /// A line as it is, one that goes ("-") or one that comes ("+").
    public struct Line: Equatable { public var mark: Character, text: String; public init(_ mark: Character, _ text: String) { self.mark = mark; self.text = text } }
    /// How it is answered: with a click, with a moment's pressure, or where it was asked because it does not fit here.
    public var way: Way { shown.isEmpty ? .there : care == nil ? .click : .marked }
    /// The folder and the kind together: what a habit is kept under. A script names itself, so it never gets one, and what goes through whole folders may come across a key, so that is asked every time.
    public var habit: String? { way == .click && !sweeps && agent != "script" ? sort.map { place + "\n" + $0 } : nil }

    public init?(agent: String, _ data: Data) {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], d["hook_event_name"] as? String == "PermissionRequest",
              let tool = d["tool_name"] as? String, !["AskUserQuestion", "ExitPlanMode"].contains(tool) else { return nil }          // those need more than a yes
        let input = d["tool_input"] as? [String: Any] ?? [:]
        let cwd = d["cwd"] as? String ?? "", home = NSHomeDirectory()
        self.agent = agent; session = d["session_id"] as? String ?? ""; folder = Self.clean((cwd as NSString).lastPathComponent)
        place = Self.clean(Reach.real(cwd) ?? cwd); if place == home || place.hasPrefix(home + "/") { place = "~" + place.dropFirst(home.count) }          // where it really happens, even when the way there is a link
        why = (input["description"] as? String).map(Self.clean).flatMap { $0.isEmpty ? nil : $0 }
        var fields: Set<String>
        switch tool {
        case "Bash": kind = .command; what = input["command"] as? String ?? ""; fields = ["command", "description", "timeout", "run_in_background", "sandbox_permissions"]
        case "WebFetch": kind = .page; what = [input["url"], input["prompt"]].compactMap { $0 as? String }.joined(separator: "\n"); fields = ["url", "prompt"]
        default: kind = .other(tool); what = input["file_path"] as? String ?? tool; fields = []
        }
        name = (d["name"] as? String).map { String(Self.clean($0).prefix(40)) }
        if kind == .command { let short = what.utf8.count <= 8192; harm = Self.harm(short ? what : String(what.prefix(2000))); grave = harm != nil; known = !short || Familiar.check(what) && !Reach.borrows(what, in: cwd); linked = known && Self.plain(what) && !Reach.stays(what, in: cwd) }          // a long one cannot be allowed here anyway, and is not read twice
        if let b = input["run_in_background"] { if let b = b as? Bool { lasting = b } else { fields = [] } }
        let short = what.utf8.count <= 8192
        secret = kind == .command && (Self.secret(what) || short && Familiar.spills(what) || known && short && (Reach.opensHome(what, in: cwd) || Reach.picksSecrets(what, in: cwd)))
        buries = kind == .command && known && short && Reach.buries(what, in: cwd)
        bait = kind == .command && short && Reach.baited(what, in: cwd)
        sweeps = kind == .command && known && what.utf8.count <= 8192 && Reach.sweeps(what, in: cwd)
        if let s = input["sandbox_permissions"] {          // Codex says it when a command has to leave the sandbox. It is shown, and a word we don't know is not guessed at
            switch s as? String { case "use_default": break; case "require_escalated": unboxed = true; default: fields = [] }
        }
        let odd = kind == .page && !(input["url"] as? String ?? "").lowercased().hasPrefix("http")
        if odd { fields = [] }          // no address to show
        whole = !grave && !secret && known && !linked && !buries && !bait && !place.isEmpty && what.contains { !$0.isWhitespace } && !fields.isEmpty && Set(input.keys).isSubset(of: fields) && Self.plain(what)
        // Everything else can be answered here as well, once all of it is there to read. That takes more room, and a card that says what to look out for.
        if case .other(let tool) = kind {
            if let path = input["file_path"] as? String, let c = Self.change(tool, input) {
                let near = Reach.inside(path, cwd), (from, end) = Reach.leads(path, cwd), to = near ?? end          // in the folder, the way from there says it all
                shown = [Line(" ", Self.visible(from.map { $0 + " \u{2192} " + Self.short(to ?? "?") } ?? near ?? Self.short(path), strict: true).0)] + c.lines
                let ways = [Reach.said(path, cwd), to].compactMap { $0 }          // the name it goes by, and where links on the way take it
                here = near != nil ? true : end.map { !$0.hasPrefix("/") }
                care = ways.contains { Self.secret($0) || Reach.keyed($0) } ? .secret : !c.clear ? .hidden : near != nil ? nil : ways.contains { $0.split(separator: "/").contains { $0.hasPrefix(".") && $0 != "." && $0 != ".." } } ? .dot : .outside
                sort = "edit"
            } else { shown = Self.listed(input); if shown.isEmpty { shown = [Line(" ", Self.clean(tool))] }; care = .tool }
        } else if what.contains(where: { !$0.isWhitespace }) {
            let (text, clear) = Self.visible(what, strict: true), more = fields.isEmpty || !Set(input.keys).isSubset(of: fields)
            shown = text.split(separator: "\n", omittingEmptySubsequences: false).map { Line(" ", String($0)) }
            let rest = Self.listed(input.filter { !["command", "description", "url", "prompt"].contains($0.key) })
            if more, !rest.isEmpty { shown += [Line(" ", "")] + rest }
            care = grave ? .grave : bait ? .bait : secret ? .secret : !clear ? .hidden : !known || odd || place.isEmpty ? .unknown : linked ? .linked : buries ? .dot : more ? .more : !Self.plain(what) ? .long : kind == .command && Reach.leaves(what, in: cwd) ? .away : unboxed ? .unboxed : nil
            sort = kind == .command ? Familiar.sort(what) : URL(string: input["url"] as? String ?? "")?.host.map { "page " + $0.lowercased() }
        }
        if shown.count > 2000 || shown.reduce(0, { $0 + $1.text.utf8.count }) > 120_000 { shown = [] }
    }

    /// The same words, with whatever would not show, or would show in another order, spelled out. In a file an emoji may keep what holds it together.
    static func visible(_ s: String, strict: Bool) -> (String, Bool) {
        var out = String.UnicodeScalarView(), clear = true
        for u in (strict ? s : s.replacingOccurrences(of: "\r\n", with: "\n")).unicodeScalars {
            let c = u.properties.generalCategory
            let bad = u != "\n" && (strict ? c == .control || c == .format || u.properties.isDefaultIgnorableCodePoint || (u.properties.isWhitespace && u != " ")
                : (c == .control && u != "\t") || u.properties.isBidiControl || c == .lineSeparator || c == .paragraphSeparator)
            if bad { clear = false; out.append(contentsOf: String(format: "\u{27E8}U+%04X\u{27E9}", u.value).unicodeScalars) } else { out.append(u) }
        }
        return (String(out), clear)
    }

    /// A path as it is said, from the home folder on.
    static func short(_ path: String) -> String { let home = NSHomeDirectory(); return path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }

    private static func rows(_ s: String, _ mark: Character) -> [Line] {
        var r = s.split(separator: "\n", omittingEmptySubsequences: false).map { Line(mark, String($0)) }
        if r.count > 1, r.last?.text.isEmpty == true { r.removeLast() }          // the line break that ends the last line is no line of its own
        return s.isEmpty ? [] : r
    }

    /// What an edit takes out and puts in, line by line. Nil when it says anything more than that.
    static func change(_ tool: String, _ input: [String: Any]) -> (lines: [Line], clear: Bool)? {
        var edits: [[String: Any]]
        switch tool {
        case "Edit": guard Set(input.keys).isSubset(of: ["file_path", "old_string", "new_string", "replace_all"]) else { return nil }; edits = [input]
        case "Write": guard Set(input.keys) == ["file_path", "content"], let c = input["content"] as? String else { return nil }; edits = [["old_string": "", "new_string": c]]
        case "MultiEdit": guard Set(input.keys) == ["file_path", "edits"], let e = input["edits"] as? [[String: Any]], !e.isEmpty, e.allSatisfy({ Set($0.keys).isSubset(of: ["old_string", "new_string", "replace_all"]) }) else { return nil }; edits = e
        default: return nil
        }
        var lines: [Line] = [], clear = true
        for (i, e) in edits.enumerated() {
            guard let old = e["old_string"] as? String, let new = e["new_string"] as? String, e["replace_all"] == nil || e["replace_all"] is Bool else { return nil }
            let (o, a) = visible(old, strict: false), (n, b) = visible(new, strict: false); clear = clear && a && b
            if i > 0 { lines.append(Line(" ", "")) }
            if e["replace_all"] as? Bool == true { lines.append(Line(" ", say("Everywhere in the file:", "文件中每一处："))) }
            lines += rows(o, "-") + rows(n, "+")
        }
        return (lines, clear)
    }

    /// Whatever else a tool was given, name by name, so that nothing is allowed unseen.
    static func listed(_ d: [String: Any]) -> [Line] {
        d.keys.sorted().flatMap { k -> [Line] in
            let v = d[k]!, name = visible(k, strict: true).0
            let text = v as? String ?? (try? JSONSerialization.data(withJSONObject: v, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed])).map { String(decoding: $0, as: UTF8.self) } ?? "\(v)"
            let r = visible(text, strict: false).0.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            return r.count == 1 ? [Line(" ", "\(name): \(r[0])")] : [Line(" ", "\(name):")] + r.map { Line(" ", "  " + $0) }
        }
    }

    /// Words that only go with the question: without whatever could turn them around.
    static func clean(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { ![.control, .format].contains($0.properties.generalCategory) })) }

    /// Short enough to read at a glance, and nothing in it that does not show or shows in another order.
    static func plain(_ s: String) -> Bool {
        s.count <= 400 && s.split(separator: "\n", omittingEmptySubsequences: false).count <= 8 && !s.unicodeScalars.contains { u in
            u != "\n" && (u.properties.generalCategory == .control || u.properties.generalCategory == .format || u.properties.isDefaultIgnorableCodePoint || (u.properties.isWhitespace && u != " "))
        } && !s.contains("     ")                                // a long gap can push the rest out of mind
    }

    /// The well-known ways to lose something for good, or to run what cannot be read here. Only to say why: what may be allowed is up to Familiar.
    static func grave(_ s: String) -> Bool { harm(s) != nil }
    /// Which of them it is. What cannot be read comes first: nothing else about such a command can be told from here.
    static func harm(_ s: String) -> Harm? {
        let line = s.replacingOccurrences(of: "\n", with: " ; ")
        func has(_ all: [String]) -> Bool { all.contains { line.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil } }
        if has([#"\b(eval|osascript)\b"#, #"\bfind\b.*-exec"#, #"\|\s*((sudo|doas)\s+)?(\S*/)?(env\s+)?(ba|z|da|k|fi)?sh\b"#, #"\|\s*((sudo|doas)\s+)?(\S*/)?(python|perl|ruby|node|osascript|xargs)"#, #"<\(|\$\(\s*(curl|wget)|`\s*(curl|wget)|base64\s+(-d|-D|--decode)"#]) { return .unseen }
        if has([#"\b(mkfs\S*|dd|diskutil|shred)\b"#, #"\brm\b.*\s-\S*[rRf]"#, #"\brm\b.*--(recursive|force)"#, #"\bfind\b.*-delete"#, #"\bgit\b.*(--force|\s-f\b|--hard|\bclean\b|filter-branch|\bbranch\b.*\s-D)"#, #"\bch(mod|own)\b.*\s-\S*R"#, #"\b(drop|truncate)\s+(table|database)\b"#, #">\s*/dev/(?!null)"#]) { return .lost }
        return has([#"\b(sudo|doas)\b"#]) ? .root : nil
    }

    /// Places where keys, passwords and sign-ins live. What is read there goes to the model, so that is decided in the agent's own app.
    /// These are the well-known names, wherever they are. What else is in a home folder is up to Reach.
    private static let known = [
        #"(^|[\s/"'=~])\.(ssh|aws|gnupg|kube|docker|dockercfg|netrc|npmrc|pgpass|my(login)?\.cnf|codex|claude|pypirc|htpasswd|vault-token|s3cfg|boto|terraformrc|password-store|config/(gh|gcloud|op)|m2/settings|gradle/gradle|git/config|git-credentials|dev\.vars|flaskenv|\w+_history)(?![\w-])"#,
        #"(?<!\*)\.env(rc)?(?!\w|\.(example|sample|template))|(?<!\w)_netrc\b|\bauth\.json\b|(?<![\w.-])(token\.json|wallet\.dat|secring\.gpg|local\.settings\.json)\b"#,
        #"\bid_(rsa|dsa|ed25519|ecdsa)(_\w+)?\b|\bssh_host_\w+_key\b|\bauthorized_keys2?\b|\bknown_hosts\b"#,
        #"\.(pem|p12|pfx|p8|pk8|pvk|ppk|snk|jks|jceks|bks|keystore|keychain(-db)?|kdbx?|ovpn|kubeconfig|tfstate)\b|(?<![\w.-])key(store)?\.properties\b"#,
        #"(?<![a-z0-9])credentials(\.\w+|\.tfrc\.json)?(?![\w/.-])"#,
        #"(?<![a-z0-9])secrets?(\.(?!example|sample|template)\w+)?\.(json|ya?ml|toml|ini|properties|xcconfig)\b(?!\.(example|sample|template))"#,
        #"(service[-_]?account|client[-_]?secret|firebase-adminsdk)(?![\w.-]*(example|sample|template|schema))[\w.-]*\.json\b"#,
    ].joined(separator: "|")
    static func secret(_ s: String) -> Bool {
        return s.range(of: known, options: [.regularExpression, .caseInsensitive]) != nil
    }

    public static func answer(_ yes: Bool) -> Data {
        var decision: [String: Any] = ["behavior": yes ? "allow" : "deny"]
        if !yes { decision["message"] = "The user said no." }
        return try! JSONSerialization.data(withJSONObject: ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]], options: .sortedKeys)
    }
}
