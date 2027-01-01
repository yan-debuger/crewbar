import Foundation

/// Whether a command does only what everyday words on the card say. It is taken apart the way a shell would do it,
/// and each program has its own short list of what is fine. Whatever is not on a list is looked at in its own window.
enum Familiar {
    static func check(_ command: String) -> Bool {
        guard let parts = split(command), !parts.isEmpty else { return false }
        return parts.allSatisfy { w in w.first.map { fine($0, Array(w.dropFirst())) } ?? false }
    }

    /// What kind of command this is: its programs, and for those with many trades the one they ply here. Looking at things is all one kind.
    /// Only asked of a command that passed `check`, so a flag is never mistaken for a trade.
    static func sort(_ command: String) -> String? {
        guard let parts = split(command), !parts.isEmpty else { return nil }
        var kinds: Set<String> = []
        for w in parts {
            guard let p = w.first else { return nil }
            let rest = packers.contains(p) ? bare(Array(w.dropFirst())) : w.dropFirst().filter { !$0.hasPrefix("-") }
            if reading.contains(p) && p != "mkdir" && p != "touch" || p == "cd" || p == "rg" || p == "sort" || p == "git" && ["status", "rev-parse", "ls-files", "blame", "shortlog", "describe", "diff", "log", "show"].contains(rest.first ?? "") { continue }
            let words = p == "gh" ? 2 : packers.contains(p) ? (rest.first == "run" ? 2 : 1) : ["git", "cargo", "go", "swift", "make", "ruff"].contains(p) ? 1 : 0
            kinds.insert(([p] + rest.prefix(words)).joined(separator: " "))
        }
        return kinds.isEmpty ? "read" : kinds.sorted().joined(separator: ", ")
    }

    /// Whether a command prints what the environment holds, where keys are often kept. That takes no file: `jq -n env` opens nothing,
    /// and every npm has a script by that name. A field called `.env` is just a field.
    static func spills(_ command: String) -> Bool {
        guard let parts = split(command) else { return false }
        return parts.contains { w in
            let rest = Array(w.dropFirst())
            switch w[0] {
            case "jq": return rest.contains(where: told)
            // gh filters what it prints in the same language. Only the word that is the filter: a search for "env" is a search.
            case "gh": return rest.contains { $0.hasPrefix("--jq=") && told(String($0.dropFirst(5))) } || zip(rest, rest.dropFirst()).contains { $0.range(of: "^(-[A-Za-z]*q|--jq)$", options: .regularExpression) != nil && told($1) }
            case _ where packers.contains(w[0]): let said = bare(rest); return said.first == "run" && said.dropFirst().contains("env")
            default: return false
            }
        }
    }

    /// Whether a filter for jq reads the environment.
    private static func told(_ filter: String) -> Bool { filter.range(of: #"(?<![\w.$])env(?!\w)|\$ENV(?!\w)"#, options: .regularExpression) != nil }

    private static let packers: Set<String> = ["npm", "pnpm", "yarn", "bun"]
    /// The words of an npm command that are neither flags nor what a flag takes: in `run -w api test` the script is `test`.
    static func bare(_ w: [String]) -> [String] {
        var out: [String] = [], taken = false
        for x in w.prefix(while: { $0 != "--" }) {
            if taken { taken = false; continue }
            if x.hasPrefix("-") { taken = ["--workspace", "--filter", "--depth"].contains(x) || !x.hasPrefix("--") && x.hasSuffix("w") } else { out.append(x) }
        }
        return out
    }

    static let star: Character = "\u{F8FF}"                             // a private character, no part of any name

    /// The commands in a line as words without their quotes. Nil for anything the shell would fill in, group or redirect.
    /// With `marked` a star the shell will fill in comes back as `star`, so it is not taken for one in quotes.
    static func split(_ s: String, marked: Bool = false) -> [[String]]? {
        var parts: [[String]] = [[]], word: String?, quote: Character?, bare = true                  // bare: no quotes in this word
        let c = Array(s); var i = 0
        func end() { if let w = word { parts[parts.count - 1].append(w); word = nil }; bare = true }
        while i < c.count {
            let x = c[i]; i += 1
            if quote == "'" { if x == "'" { quote = nil } else { word!.append(x) }; continue }
            if x == "$", let v = ["HOME", "PWD"].first(where: { c[i...].starts(with: Array($0)) }), i + v.count == c.count || !(c[i + v.count].isLetter || c[i + v.count].isNumber || c[i + v.count] == "_") {
                word = (word ?? "") + "$" + v; i += v.count; continue
            }
            if x == "$" || x == "`" { return nil }
            if quote == "\"" {
                if x == "\"" { quote = nil } else if x == "\\", i < c.count, "\"\\".contains(c[i]) { word!.append(c[i]); i += 1 } else { word!.append(x) }
                continue
            }
            switch x {
            case "'", "\"": quote = x; word = word ?? ""; bare = false
            case "\\": if i < c.count, c[i] == "'" { word = (word ?? "") + "'"; bare = false; i += 1 } else { return nil }          // a lone quote, the way it is always written. The rest is rarely needed and easily misread
            case " ": end()
            case "\t", "\r": return nil                                         // the shell parts words there too, and nobody writes a command that way
            case "\n", ";": end(); parts.append([])
            case "|", "&":
                end(); if i < c.count, c[i] == x { i += 1 } else if i < c.count, c[i] == "&" || c[i] == ">" { return nil }
                parts.append([])
            case ">":                                                           // only to say that nobody wants to see it
                let rest = String(c[i...]); if let w = word, !bare || !["1", "2"].contains(w) { return nil }; word = nil
                if let r = rest.range(of: #"^(&[12]|\s?/dev/null)(?=[\s;|&]|$)"#, options: .regularExpression) { i += rest.distance(from: rest.startIndex, to: r.upperBound) } else { return nil }
            case "<", "(", ")", "{", "}", "!", "#", "[", "]", "?", "^": return nil
            case "*" where parts[parts.count - 1].isEmpty || word.map { $0.isEmpty || $0.hasPrefix("-") } ?? true: return nil          // could turn into a flag
            case "*" where marked: word = (word ?? "") + String(star)
            default: word = (word ?? "") + String(x)
            }
        }
        guard quote == nil else { return nil }
        end()
        return parts.filter { !$0.isEmpty }
    }

    /// Only these flags: long ones up to the equals sign, short ones letter by letter, with a number if they take one.
    private static func only(_ words: [String], _ short: String = "", _ long: String = "") -> Bool {
        let long = Set(long.split(separator: " ").map(String.init))
        return words.allSatisfy { w in
            if !w.hasPrefix("-") || w == "-" || w == "--" { return true }
            if w.hasPrefix("--") { return long.contains(String(w.dropFirst(2).prefix { $0 != "=" })) }
            return w.dropFirst().allSatisfy { short.contains($0) || ("0"..."9").contains($0) }
        }
    }
    /// Whether every flag is one of these. A short one stands alone, or takes the rest of its word or else the next word. A long one is spelled out in full, and after `--` the rest are names.
    /// `valued` are the long ones that take something: with no `=`, some programs take the next word for it even when that is `--`, and then what follows is a flag again.
    private static func flags(_ w: [String], alone: String, taking: String, long: String, valued: String, numbers: Bool = false) -> Bool {
        let long = Set(long.split(separator: " ").map(String.init)), valued = Set(valued.split(separator: " ").map(String.init))
        var i = 0
        while i < w.count {
            let x = w[i]; i += 1
            if x == "--" { return true }
            if !x.hasPrefix("-") || x == "-" { continue }
            if x.hasPrefix("--") {
                let name = String(x.dropFirst(2).prefix { $0 != "=" })
                guard long.contains(name) || valued.contains(name) else { return false }
                if valued.contains(name), !x.contains("="), i < w.count, w[i] == "--" { return false }
                continue
            }
            let letters = Array(x.dropFirst())
            for (k, f) in letters.enumerated() {
                if taking.contains(f) { if k == letters.count - 1 { i += 1 }; break }
                guard alone.contains(f) || numbers && f.isNumber else { return false }
            }
        }
        return true
    }

    /// One grep is not like the other. ugrep, which may go by that name, has flags that start a program (--filter, --pager) or write a file (--save-config).
    /// So only the flags every grep has. Left out on purpose: -R, -S and -O, which follow links (GNU's -R all of them, the Mac's -S and -O),
    /// -d and -D, which go into folders without saying -r, and -z and -Z, which mean something else to each.
    private static func grep(_ w: [String]) -> Bool {
        flags(w, alone: "EFGPivnlLcoqshHrwxabIUTyV", taking: "efmABC",
              long: "count extended-regexp files-with-matches files-without-match fixed-strings basic-regexp perl-regexp ignore-case no-ignore-case invert-match line-number line-regexp no-filename with-filename no-messages null null-data only-matching quiet silent recursive text word-regexp line-buffered byte-offset initial-tab help version",
              valued: "after-context before-context context exclude exclude-dir exclude-from regexp file include include-dir max-count binary-files label color colour", numbers: true)
    }
    /// rg the same way. Left out: --pre and --hostname-bin, which name a program to run, -z, which starts whatever unpacks that kind of file, and -L, which follows links.
    private static func rg(_ w: [String]) -> Bool {
        flags(w, alone: "sFivxUPSaw.ubnN0opqHIclhV", taking: "efgtTjmMdErABC",
              long: "case-sensitive crlf fixed-strings ignore-case invert-match line-regexp mmap multiline multiline-dotall no-unicode null-data pcre2 smart-case stop-on-nonmatch text word-regexp auto-hybrid-regex no-pcre2-unicode binary glob-case-insensitive hidden ignore-file-case-insensitive no-ignore no-ignore-dot no-ignore-exclude no-ignore-files no-ignore-global no-ignore-parent no-ignore-vcs no-require-git one-file-system unrestricted block-buffered byte-offset column heading help include-zero line-buffered line-number no-line-number max-columns-preview null only-matching passthru pretty quiet trim vimgrep with-filename no-filename sort-files count count-matches files-with-matches files-without-match json debug no-ignore-messages no-messages stats trace files no-config pcre2-version type-list version no-heading no-column no-follow no-hidden no-mmap no-text no-binary no-trim no-stats no-json no-multiline no-crlf no-pcre2 no-fixed-strings no-invert-match",
              valued: "dfa-size-limit engine regex-size-limit iglob ignore-file max-filesize type-add type-clear color colors context-separator field-context-separator field-match-separator hyperlink-format path-separator sort sortr generate regexp file glob type type-not threads max-count max-columns max-depth maxdepth encoding replace after-context before-context context")
    }
    private static func has(_ words: [String], _ flags: String...) -> Bool {
        words.contains { w in flags.contains { f in f.count == 1 ? w.hasPrefix("-") && !w.hasPrefix("--") && w.contains(f) : w.hasPrefix("--") && w.count > 2 && (w.dropFirst(2).hasPrefix(f) || f.hasPrefix(w.dropFirst(2).prefix { $0 != "=" })) } }
    }

    /// Whatever flags they are given, these only read, or make something new and empty.
    private static let reading: Set<String> = ["ls", "cat", "head", "tail", "wc", "grep", "cut", "diff", "echo", "pwd", "mkdir", "touch", "which", "stat", "du", "df", "true", "sleep", "jq"]

    private static func fine(_ program: String, _ w: [String]) -> Bool {
        if w.contains(where: { $0.hasPrefix("@") }) { return false }          // many programs take this as more flags, from a file that is not on the card
        // These walk into folders. Told to follow links on the way, they leave the folder with nothing on the card to say so.
        if program == "grep", !grep(w) { return false }
        if ["ls", "du"].contains(program), has(w, "L", "dereference") { return false }
        // jq may take what it does from a file or a module, and then that is not on the card. So only the flags that say how to read and how to print.
        if program == "jq", !only(w, "rcesnSjMCaRhV", "raw-output compact-output exit-status slurp null-input sort-keys join-output monochrome-output color-output ascii-output raw-input tab indent arg argjson args jsonargs slurpfile rawfile stream seq unbuffered help version") || w.contains(where: { $0.range(of: #"(?<![\w.$])(import|include)(?!\w)"#, options: .regularExpression) != nil }) { return false }
        if reading.contains(program) { return true }
        let sub = w.first ?? "", rest = Array(w.dropFirst()), own = Array(rest.prefix { $0 != "--" })          // after -- it is up to the project's own script
        // These run what they are pointed at, or settings next to it, so they stay in the folder the card names.
        if ["npm", "pnpm", "yarn", "bun", "go", "cargo", "swift", "make", "tsc", "eslint", "prettier", "vitest", "jest", "pytest", "ruff", "mypy", "rspec"].contains(program),
           w.contains(where: { a in let v = a.split(separator: "=", maxSplits: 1).last.map(String.init) ?? ""; return [a, v].contains { $0.hasPrefix("/") || $0.hasPrefix("~") || $0.hasPrefix("$") || $0.components(separatedBy: "/").contains("..") || $0.lowercased().hasPrefix("file:") } }) { return false }
        // The project's own scripts may run, but not when the name says that it reaches beyond the project.
        if ["make", "npm", "pnpm", "yarn", "bun"].contains(program), w.contains(where: { $0.range(of: "install|deploy|publish|release", options: [.regularExpression, .caseInsensitive]) != nil }) { return false }
        switch program {
        case "cd": return w.count == 1 && !["/", "~", "-", "$"].contains(String(sub.prefix(1))) && !sub.contains("..") && !sub.isEmpty          // further in, so the folder on the card stays true
        case "rg": return rg(w)
        case "sort": return only(w, "nrufhVbk", "numeric-sort reverse unique")
        case "rsync": return only(w, "avzrhnPtuipcq", "archive verbose compress recursive human-readable dry-run partial progress times update stats exclude") && !w.contains { $0.contains(":") }
        case "make": return w.allSatisfy { !$0.contains("=") && (!$0.hasPrefix("-") || $0.range(of: #"^-j\d*$"#, options: .regularExpression) != nil) }
        // `run` starts what the project calls by that name. Where there is no such script, bun goes on to any program on the Mac, so with bun it cannot be told from here. What yarn goes on to is looked up on the disk (Reach.borrows).
        // -w and --workspace are npm's. To pnpm -w takes nothing and to yarn it is no flag, so what is read as its value here would be the script there.
        case "npm", "pnpm", "yarn", "bun": return ["test", "run", "start", "ls", "list", "outdated"].contains(sub) && (program == "npm" || !has(own, "w", "workspace") && (program != "yarn" || !has(own, "filter"))) && (sub != "run" || program != "bun" && (bare(rest).first ?? "").range(of: #"^[A-Za-z0-9:_-]+$"#, options: .regularExpression) != nil) && only(own, "srw", "silent if-present workspace workspaces filter watch coverage depth json")
        case "cargo": return ["build", "test", "check", "clippy", "run", "doc", "tree"].contains(sub) && only(own, "rpvqjF", "release all workspace all-features all-targets features no-default-features package bin lib tests verbose quiet locked offline no-deps jobs")
        case "go": return (["test", "vet", "version", "list"].contains(sub) || sub == "build" && rest.contains("./...")) && rest.allSatisfy { !$0.hasPrefix("-") || ["-v", "-race", "-run", "-count", "-cover", "-short", "-timeout", "-bench", "-json", "-m"].contains(String($0.prefix { $0 != "=" })) }
        case "swift": return ["build", "test"].contains(sub) && only(rest, "cvjq", "configuration product target filter skip parallel verbose quiet num-workers build-tests show-bin-path enable-code-coverage")
        case "tsc": return w.contains("--noEmit") && !w.contains("--") && !zip(w, w.dropFirst()).contains { $0 == "--noEmit" && !$1.hasPrefix("-") } && only(w, "pw", "noEmit project watch pretty strict skipLibCheck")          // a word right after it could switch it off again
        case "eslint": return only(w, "", "ext quiet max-warnings")
        case "prettier": return only(w, "cl", "check list-different")
        case "vitest": return sub != "init" && only(w, "t", "run watch coverage silent")          // init installs
        case "jest": return only(w, "it", "watch watchAll coverage verbose silent ci bail runInBand testNamePattern")
        case "pytest": return only(w, "vqxskm", "verbose quiet exitfirst maxfail lf last-failed ff tb durations")
        case "ruff": return sub == "check" && only(rest, "q", "select ignore statistics diff quiet")
        case "mypy": return only(w, "", "strict ignore-missing-imports pretty")
        case "rspec": return only(w, "e", "fail-fast only-failures")
        case "gh":
            // Looking only, with the flags these nine have (all but --web), and at GitHub itself: pointed at another server, gh sends that one whatever token it has for it.
            guard [["pr", "view"], ["pr", "list"], ["pr", "status"], ["pr", "checks"], ["pr", "diff"], ["issue", "view"], ["issue", "list"], ["run", "view"], ["run", "list"]].contains(Array(w.prefix(2))),
                  only(rest, "cqtRaABdHlLSsiemjvbu", "comments jq json template repo app assignee author base draft head label limit search state conflict-status fail-fast interval required watch allow-escape-sequences color exclude name-only patch mention milestone type attempt exit-status job log log-failed verbose all branch commit created event status user workflow help") else { return false }
            let github = #"^https://github\.com/[^/]"#
            for (i, x) in rest.enumerated() {
                if x.contains("://"), x.range(of: #"^(--repo=)?https://github\.com/[^/]"#, options: .regularExpression) == nil { return false }
                let repo = x.hasPrefix("--repo=") ? String(x.dropFirst(7)) : i > 0 && rest[i - 1].range(of: "^(-[A-Za-z]*R|--repo)$", options: .regularExpression) != nil ? x : nil
                if let repo, repo.range(of: github, options: .regularExpression) == nil, repo.range(of: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) == nil { return false }          // owner/name, with no server before it: not host/owner/name, nor git@host:owner/name
                if x.range(of: #"(?<![\w.$])(import|include)(?!\w)"#, options: .regularExpression) != nil, x.hasPrefix("--jq=") || i > 0 && rest[i - 1].range(of: "^(-[A-Za-z]*q|--jq)$", options: .regularExpression) != nil { return false }
            }
            return true
        case "git": return git(sub, rest)
        default: return false
        }
    }

    /// The ones that lose nothing. An alias cannot stand in for these names, and anything before them, such as -c, is not taken.
    private static func git(_ sub: String, _ w: [String]) -> Bool {
        let near = !w.contains { $0.contains(":") || $0.hasPrefix("+") }          // a remote by its name, a branch to the one of the same name
        let worded = w.contains { $0.range(of: #"^(-[a-z]*m|--message(=.*)?)$"#, options: .regularExpression) != nil }          // without its message git opens an editor
        switch sub {
        case "status", "rev-parse", "ls-files", "describe": return true
        case "diff", "log", "show", "blame", "shortlog": return !has(w, "O", "output", "ext-diff", "textconv")          // --output empties the file it names, and blame and shortlog take it like log does
        case "add": return only(w, "Aupvn", "all update patch verbose dry-run")
        case "commit": return worded && only(w, "amsvq", "all message signoff verbose quiet allow-empty")
        case "push": return near && only(w, "uvqn", "set-upstream tags follow-tags verbose quiet dry-run")
        case "fetch": return near && only(w, "vqt", "all tags verbose quiet dry-run")
        case "pull": return near && w.contains("--ff-only") && only(w, "vq", "ff-only verbose quiet")          // a merge would ask for a message
        case "branch": return only(w, "arvl", "all remotes list verbose show-current merged no-merged contains sort format")
        case "tag": return (worded || !w.contains { $0.hasPrefix("-a") || $0 == "--annotate" || $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains("a") }) && only(w, "almn", "annotate list message sort contains points-at")
        case "switch": return only(w, "cdt", "create detach track")
        case "checkout": return w.first == "-b" && w.count <= 3 && only(Array(w.dropFirst()))          // a new branch. The rest can throw work away
        case "stash": return w.isEmpty || ["push", "list", "show"].contains(w[0]) && only(w, "mup", "message include-untracked patch stat")
        case "remote": return w.isEmpty || w == ["-v"]
        default: return false
        }
    }
}
