import Foundation

/// Where the words of a command lead on this disk. Familiar reads only the words, and a link in the folder
/// can make a name that looks close by lead anywhere: `build/` may really be ~/Library/LaunchAgents.
/// So every word that could name something is walked here the way the system would, one name at a time.
enum Reach {
    /// Their words are never files.
    private static let wordsOnly: Set<String> = ["echo", "sleep", "which", "true", "pwd"]
    /// How many names one word may make us look at. A walk that needs more is not allowed here.
    private static let limit = 5000
    /// Codex keeps whole projects in ~/.codex/worktrees/<id>: those are work, not secrets.
    static var trees = NSHomeDirectory() + "/.codex/worktrees"

    /// False when a word goes through a link inside `folder` to somewhere outside it or to nothing yet, when it climbs out
    /// with `..` after such a link (so what it says is not where it goes), or when a pattern could pick up such a link.
    /// Words that simply name another place (`/etc/hosts`, `~/x`, `../x`) are left to the card, which shows them as they are.
    /// With no such folder on this disk there is nothing to compare, and the words alone decide.
    static func stays(_ command: String, in folder: String) -> Bool {
        guard let root = real(folder), let parts = Familiar.split(command) else { return true }
        var heres = [root]                                                // cd may or may not have worked, so each word is read from every place it could be
        for words in parts {
            guard let program = words.first, !wordsOnly.contains(program) else { continue }
            let rest = Array(words.dropFirst())
            if program == "cd" {
                guard let to = rest.first else { continue }
                if to.contains("*") { return false }                       // which folder it lands in is up to the pattern
                for here in heres { var budget = limit; if case .out = walk(to, from: here, root, &budget) { return false } }
                heres += heres.compactMap { real(to.hasPrefix("/") ? to : $0 + "/" + to) }.filter { !heres.contains($0) }
                continue
            }
            // diff opens what is inside the folders it is given: the names right there, and everything below with -r.
            let deep = program == "diff" && rest.contains { $0.range(of: #"^(-[A-Za-z0-9]*r|--rec)"#, options: .regularExpression) != nil }
            for w in rest {
                for name in names(in: w) {
                    for here in heres {
                        var budget = limit
                        switch walk(name, from: here, root, &budget) {
                        case .out: return false
                        case .stays(let end): if program == "diff", let end, !tree(end, root, deep: deep, &budget) { return false }
                        }
                    }
                }
            }
        }
        return true
    }

    /// Whether a word leads into a hidden folder or the Library of somebody's home, where keys and sign-ins are kept,
    /// or a search goes through a home as a whole. Read as places, not as text, so another way to spell one changes nothing.
    static func opensHome(_ command: String, in folder: String) -> Bool {
        guard let parts = Familiar.split(command) else { return false }
        let folder = onDisk(place(folder, from: "/"))          // spelled out first, whatever way the agent wrote it
        let mine = under(folder, trees)?.isEmpty == false ? [folder, onDisk(real(folder) ?? folder)] : []
        var heres = [folder]; if let r = real(folder).map(onDisk), r != folder { heres.append(r) }
        for words in parts {
            guard let program = words.first, !wordsOnly.contains(program) else { continue }
            let rest = Array(words.dropFirst())
            if program == "cd" { heres += heres.map { place(rest.first ?? "~", from: $0) } }
            let search = program == "rg" || program == "grep" && rest.contains { $0.range(of: #"^(-[A-Za-z0-9]*[rR]|--(deref|rec|dir))"#, options: .regularExpression) != nil } || program == "git" && rest.contains("grep")
            let wide = !["cd", "ls", "stat", "du", "df", "mkdir", "touch"].contains(program)          // those only see names and sizes
            for name in rest.flatMap(names) + ["."] {          // with no word at all it is about the folder it is in
                let wide = name == "." && !rest.contains(".") ? search && !named(rest, program) : wide
                for here in heres {
                    let p = place(name, from: here)
                    if [p, real(p) ?? p].map(onDisk).contains(where: { q in !mine.contains { under(q, $0) != nil } && hidden(q, wide: wide) }) { return true }
                }
            }
        }
        return false
    }

    /// Whether a word, once its quotes are gone and its pattern is filled in, may name something hidden or a well-known place for keys.
    /// A pattern that starts with a dot is enough, there or not: it can be there by the time the command runs. Any other is read from the disk.
    static func picksSecrets(_ command: String, in folder: String) -> Bool {
        guard let parts = Familiar.split(command, marked: true) else { return false }
        if command.contains(Familiar.star) { return true }
        let root = real(folder)
        var heres = [root ?? folder]
        for words in parts {
            guard let program = words.first else { continue }
            let rest = Array(words.dropFirst())
            for (i, w) in rest.enumerated() {
                if Ask.secret(w.replacingOccurrences(of: String(Familiar.star), with: "")) { return true }          // `.e""nv`, and `conf/*.env`
                if wordsOnly.contains(program) { continue }
                if program == "git", ["commit", "tag"].contains(rest[0]), w.hasPrefix("--message=") || i > 0 && rest[i - 1].range(of: "^(-[a-z]*m|--message)$", options: .regularExpression) != nil { continue }          // a message, not a file
                // `$PWD-old` and `$PWD*` are other folders than the one on the card.
                if w.range(of: #"\$(HOME|PWD)(?!/|$)"#, options: .regularExpression) != nil { return true }
                let theirs = own(w.replacingOccurrences(of: String(Familiar.star), with: "*"), after: i > 0 ? rest[i - 1] : "", program)
                if theirs.contains(where: pointed) { return true }
                let looked = program == "git" && (["grep", "status"].contains(rest[0]) || w.range(of: "^(-[SG]|--(grep|author)=)", options: .regularExpression) != nil || i > 0 && ["-S", "-G", "--grep", "--author"].contains(rest[i - 1]))          // a word to look for
                for name in names(in: w) where keyed(name.replacingOccurrences(of: String(Familiar.star), with: "")) && !looked {
                    if name.contains(Familiar.star) { return true }
                    let there = heres.compactMap { real(place(name, from: $0)) }
                    if there.contains(where: isKey) || there.isEmpty && certain(name) && (opens.contains(program) || ["grep", "rg", "jq"].contains(program) && name.contains("/") || program == "git" && ["show", "diff", "log", "blame", "add"].contains(rest[0])) { return true }
                }
                for name in names(in: w) + (program == "git" ? theirs.map { $0.replacingOccurrences(of: "*", with: String(Familiar.star)) } : []) {
                    if name.split(separator: "/").contains(where: guessed) { return true }
                    guard let root else { continue }
                    for here in heres { var budget = limit; if finds(place(name, from: here), root, &budget) { return true } }
                }
            }
            if program == "cd", let to = rest.first { heres += heres.compactMap { real(place(to, from: $0)) }.filter { !heres.contains($0) } }
        }
        return false
    }

    /// A name that is often a private key's, and as often something else: `server.key`, but also a Keynote document or `item.key` in code; `deploy_rsa`, but also a branch.
    static func keyed(_ path: String) -> Bool { certain(path) || path.range(of: #"\w[-_](rsa|dsa|ecdsa|ed25519)$|(^|/)kubeconfig$"#, options: [.regularExpression, .caseInsensitive]) != nil }
    private static func certain(_ path: String) -> Bool { path.range(of: #"\.key(\.(bak|backup|old|orig|save)|~)?$"#, options: [.regularExpression, .caseInsensitive]) != nil }
    /// So a file that is there is judged by its size, without being opened: a key takes a few kilobytes, a Keynote document is a folder or far bigger.
    private static func isKey(_ path: String) -> Bool {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path), a[.type] as? FileAttributeType != .typeDirectory else { return false }
        return (a[.size] as? Int ?? 0) <= 65536
    }
    /// What opens the files it is given. To anything else a word like that, with no such file, is just a word.
    private static let opens: Set<String> = ["cat", "head", "tail", "wc", "diff", "touch", "rsync", "sort", "cut", "stat", "ls"]

    /// A name with a star in it that is hidden, or the beginning of a key's usual name.
    private static func guessed(_ name: Substring) -> Bool {
        guard let i = name.firstIndex(of: Familiar.star) else { return false }
        let head = name[..<i].lowercased()
        return head.hasPrefix(".") || head.count >= 3 && ["id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", "credentials"].contains { $0.hasPrefix(head) }
    }

    /// The files a search is limited to, when that is what this word says. Nil when it is about something else.
    private static func scope(_ word: String, after flag: String, _ program: String) -> String? {
        let long = program == "rg" ? "^--(i?glob|type-add)" : "^--inc[a-z]*"
        if let r = word.range(of: long + "=", options: .regularExpression) { return String(word[r.upperBound...]) }
        if program == "rg", !word.hasPrefix("--"), let r = word.range(of: "^-[A-Za-z0-9]*?g=?", options: .regularExpression), r.upperBound < word.endIndex { return String(word[r.upperBound...]) }
        return flag.range(of: long + "$" + (program == "rg" ? "|^-[A-Za-z0-9]*g$" : ""), options: .regularExpression) != nil ? word : nil
    }
    /// The patterns in a word that the program fills in by itself, quotes or not: a path for git, the files a search is limited to.
    private static func own(_ word: String, after flag: String, _ program: String) -> [String] {
        guard ["git", "rg", "grep"].contains(program), let glob = program == "git" ? word : scope(word, after: flag, program), program == "git" || !glob.hasPrefix("!") else { return [] }          // ! is what to leave out
        return glob.contains(where: { "*?[{\\".contains($0) }) || program != "git" && keyed(glob) ? spelled(glob) : []
    }
    /// {a,b} spelled out.
    private static func spelled(_ glob: String) -> [String] {
        var all = [glob]
        while let k = all.firstIndex(where: { $0.range(of: #"\{[^{}]*\}"#, options: .regularExpression) != nil }), all.count < 200 {
            let g = all.remove(at: k), r = g.range(of: #"\{[^{}]*\}"#, options: .regularExpression)!
            all += g[r].dropFirst().dropLast().split(separator: ",", omittingEmptySubsequences: false).map { g.replacingCharacters(in: r, with: String($0)) }
        }
        return all
    }

    /// Whether a command goes through whole folders and may open, copy or stage what is hidden in there, or a key nobody thought of.
    /// One that names its files, or only takes kinds of files that hold no keys, does not. Nor does `git diff`: what git tracks is in the project's history already.
    static func sweeps(_ command: String, in folder: String) -> Bool {
        guard let parts = Familiar.split(command, marked: true) else { return true }
        var heres = [real(folder) ?? folder]
        for words in parts {
            guard let program = words.first else { continue }
            let rest = Array(words.dropFirst()), plain = rest.filter { !$0.hasPrefix("-") }
            func a(_ kind: FileAttributeType, _ w: String) -> Bool { heres.contains { here in var budget = limit; return finds(place(w, from: here), "/", &budget) { type($0) == kind } } }
            func dir(_ w: String) -> Bool { a(.typeDirectory, w) }
            func files(_ w: [String]) -> Bool { !w.isEmpty && w.allSatisfy { !dir($0) && a(.typeRegular, $0) } }
            func has(_ pattern: String) -> Bool { rest.contains { $0.range(of: pattern, options: .regularExpression) != nil } }
            switch program {
            case "cd": if let to = rest.first { heres += heres.compactMap { real(place(to, from: $0)) }.filter { !heres.contains($0) } }
            case "grep" where has(#"^(-[A-Za-z0-9]*[rR]|--(deref|rec|dir)|-[A-Za-z0-9]*d)"#), "rg":
                let limits = rest.enumerated().compactMap { i, w in scope(w.replacingOccurrences(of: String(Familiar.star), with: "*"), after: i > 0 ? rest[i - 1] : "", program) }.filter { !$0.hasPrefix("!") }
                if limits.contains(where: { spelled($0).contains(where: loose) }) { return true }
                if named(rest, program), files(Array(plain.dropFirst())) { continue }
                if program == "grep" { if limits.isEmpty { return true }; continue }
                // A kind of file, like a pattern, brings back even what is hidden.
                let kinds = rest.enumerated().compactMap { i, w -> String? in
                    if i > 0, rest[i - 1].range(of: "^(-[a-su-zA-Z0-9]*t|--type)$", options: .regularExpression) != nil { return w }
                    if w.hasPrefix("--type=") { return String(w.dropFirst(7)) }
                    return !w.hasPrefix("--") && w.count > 2 ? w.range(of: "^-[a-su-zA-Z0-9]*t", options: .regularExpression).flatMap { $0.upperBound < w.endIndex ? String(w[$0.upperBound...]) : nil } : nil
                }
                if kinds.contains(where: { !harmless.contains($0) }) || has("^--type-add") { return true }
                if limits.isEmpty, kinds.isEmpty, has(#"^(-[A-Za-z0-9]*[u.]|--(hidden|unrestricted|no-ignore))"#) { return true }
            case "diff": if plain.contains(where: dir) || has(#"^(-[A-Za-z0-9]*r|--rec)"#) { return true }
            case "rsync": if !files(plain.dropLast()) { return true }
            case "git" where rest == ["remote", "-v"]: return true          // an address may have a password in it, so this one is shown each time
            case "git" where rest.first == "diff": if has("^--no-i") && plain.contains(where: dir) || !rest.contains("--") && plain.dropFirst().filter(dir).count > 1 { return true }          // two folders, tracked or not
            case "git" where rest.first == "stash":
                for (i, w) in rest.enumerated() where rest[i - (i > 0 ? 1 : 0)].range(of: "^(-[a-z]*m|--message)$", options: .regularExpression) == nil {
                    if w.range(of: "^(-[a-z]*u|--include-u)", options: .regularExpression) != nil { return true }          // what git does not track yet goes along, or is shown
                }
            case "git" where rest.first == "add":
                if has("^(-[A-Za-z]*A|--al)") { return true }
                if has("^(-[A-Za-z]*u|--up)") { continue }                 // only what is tracked
                if plain.dropFirst().contains(where: { w in dir(w) || w.hasPrefix(":") || w.contains(where: { "*?[".contains($0) }) && loose(w) }) { return true }
            default: continue
            }
        }
        return false
    }
    /// Whether rsync copies onto something hidden, or a folder it copies brings hidden files of its own to where it is copied. An edit of such a file is marked, so this is as well.
    /// Only the names right in the folder are looked at, as they are what lands at the top of the other one.
    static func buries(_ command: String, in folder: String) -> Bool {
        guard let parts = Familiar.split(command) else { return false }
        let root = real(folder) ?? folder
        var heres = [root]
        func dotted(_ p: String) -> Bool { p.split(separator: "/").contains { $0.hasPrefix(".") } }
        for words in parts {
            let plain = words.dropFirst().filter { !$0.hasPrefix("-") }
            if words.first == "cd", let to = plain.first { heres += heres.compactMap { real(place(to, from: $0)) }.filter { !heres.contains($0) } }
            guard words.first == "rsync", plain.count > 1, let to = plain.last else { continue }
            for here in heres {
                var end = place(to, from: here), tail = ""
                while real(end) == nil, end != "/" { tail = "/" + (end as NSString).lastPathComponent + tail; end = (end as NSString).deletingLastPathComponent }          // as far as it is there, links followed
                let full = (real(end) ?? end) + tail
                if dotted(under(full, root) ?? full) { return true }
                for from in plain.dropLast() {
                    let p = place(from, from: here)
                    guard from.hasSuffix("/") || from == "." || from.hasSuffix("/.") else { if (p as NSString).lastPathComponent.hasPrefix(".") { return true }; continue }          // the folder itself goes over, under its own name
                    guard type(p) != nil else { continue }
                    guard let names = try? FileManager.default.contentsOfDirectory(atPath: p) else { return true }          // not ours to look into, so not said to be plain
                    if names.contains(where: { $0.hasPrefix(".") && $0 != ".DS_Store" }) { return true }
                }
            }
        }
        return false
    }

    /// Whether a command runs in a folder that git takes for a repository without its being one: no `.git` of its own, but HEAD, objects and refs right in it.
    /// Git then follows the `config` next to them, which can name a program to run, and so does whatever asks git. Such a folder comes along with a clone like any other.
    /// Git looks from where it stands upwards and takes the first it finds, so that is done here.
    static func baited(_ command: String, in folder: String) -> Bool {
        guard let parts = Familiar.split(command) else { return false }
        var heres = [real(folder) ?? folder]
        for words in parts where words.first == "cd" {
            if let to = words.dropFirst().first(where: { !$0.hasPrefix("-") }) { heres += heres.compactMap { real(place(to, from: $0)) }.filter { !heres.contains($0) } }
        }
        func there(_ p: String) -> Bool { FileManager.default.fileExists(atPath: p) }
        return heres.contains { here in
            var at = here
            while true {
                // Its own `.git` is what git takes, when that has the three in it, and so is the file that stands for one. A HEAD that is a link to nothing yet still counts for git, so the made-up one is told by the names alone.
                if type(at + "/.git") == .typeRegular || there(at + "/.git/HEAD") && there(at + "/.git/objects") && there(at + "/.git/refs") { return false }
                if type(at + "/HEAD") != nil, type(at + "/objects") != nil, type(at + "/refs") != nil { return true }
                if at == "/" || at.isEmpty { return false }
                at = (at as NSString).deletingLastPathComponent
            }
        }
    }

    /// Whether `yarn run` would start a tool the project has installed, not a script of its own: one by that name is in node_modules/.bin here or further up,
    /// or the project keeps its tools where they cannot be looked up (Plug'n'Play). After `--` such a tool takes whatever it is given.
    static func borrows(_ command: String, in folder: String) -> Bool {
        guard let parts = Familiar.split(command) else { return false }
        var heres = [real(folder) ?? folder]
        for words in parts {
            let rest = Array(words.dropFirst())
            if words.first == "cd", let to = rest.first(where: { !$0.hasPrefix("-") }) { heres += heres.compactMap { real(place(to, from: $0)) }.filter { !heres.contains($0) } }
            guard words.first == "yarn" else { continue }
            let said = Familiar.bare(rest)
            guard let name = said.first == "run" ? said.dropFirst().first : ["test", "start"].contains(said.first ?? "") ? said.first : nil, !name.contains("/") else { continue }
            for here in heres {
                var at = here
                while true {
                    if type(at + "/node_modules/.bin/" + name) != nil || type(at + "/.pnp.cjs") != nil || type(at + "/.pnp.js") != nil { return true }
                    if at == "/" || at.isEmpty { break }
                    at = (at as NSString).deletingLastPathComponent
                }
            }
        }
        return false
    }

    /// Kinds of files, as rg calls them, that keep no keys.
    private static let harmless: Set<String> = ["swift", "py", "python", "js", "ts", "typescript", "rust", "go", "java", "kotlin", "ruby", "rb", "php", "c", "cpp", "h", "objc", "cs", "csharp", "css", "sass", "less", "html", "md", "markdown", "rst", "vue", "svelte", "scala", "dart", "lua", "elixir", "haskell", "sql", "tex", "svg", "graphql", "protobuf"]
    /// Whether a pattern takes in any of the usual names for keys.
    private static func loose(_ glob: String) -> Bool {
        guard let last = glob.split(separator: "/").last.map(String.init) else { return true }
        return [".env", ".env.local", ".dev.vars", ".flaskenv", ".netrc", ".npmrc", "id_rsa", "deploy_rsa", "credentials", "credentials.csv", "authorized_keys", "kubeconfig", "server.key", "server.pem", "x.p12", "x.jks", "secrets.json", "secrets.yaml", "secrets.yml", "secrets.toml", "secrets.ini", "secrets.xcconfig", "key.properties", "terraform.tfstate", "wallet.dat"].contains { matches(last, $0, dots: true) }
    }

    /// Whether such a pattern is after something hidden or a key. Its star takes a leading dot too. One that is nothing but stars says no more than the search itself.
    private static func pointed(_ glob: String) -> Bool {
        let bare = glob.replacingOccurrences(of: "*", with: ""); if Ask.secret(bare) || keyed(bare) { return true }
        let glob = glob.range(of: #"^(:\([^)]*\)|:[!/^]+|[A-Za-z0-9]+:)"#, options: .regularExpression).map { String(glob[$0.upperBound...]) } ?? glob          // git's own marks, or the name of a kind of file
        return glob.split(separator: "/").map(String.init).contains { n in
            guard n.contains(where: { "*?[\\{".contains($0) }), n.contains(where: { $0 != "*" }) else { return false }
            return n.hasPrefix(".") || guessed(n.replacingOccurrences(of: "*", with: String(Familiar.star))[...]) || [".env", ".envrc", ".netrc", ".npmrc", "id_rsa", "id_ed25519", "credentials", "x.key"].contains { matches(n, $0, dots: true) }
        }
    }

    /// Whether a path, its stars filled in from the disk as a shell would, ends inside `root`, links followed, at what is looked for: a well-known place for keys.
    private static func finds(_ path: String, _ root: String, _ budget: inout Int, _ hit: ((String) -> Bool)? = nil) -> Bool {
        func look(_ at: String, _ names: ArraySlice<String>, _ budget: inout Int) -> Bool {
            budget -= 1; if budget < 0 { return true }                     // too much to look through, so not said to be harmless
            guard let i = names.firstIndex(where: { $0.contains(Familiar.star) }) else {
                guard let r = real(names.reduce(at) { $0 + "/" + $1 }), let rest = under(r, root) else { return false }
                return hit.map { $0(r) } ?? (Ask.secret(rest) || keyed(r) && isKey(r))
            }
            let at = names[..<i].reduce(at) { $0 + "/" + $1 }, name = names[i], left = names[(i + 1)...]
            guard let all = try? FileManager.default.contentsOfDirectory(atPath: at.isEmpty ? "/" : at) else { return type(at) == .typeDirectory }          // a folder we are kept out of: what the pattern picks up in there is not known, so not said to be harmless
            if !left.isEmpty, name.count > 1, name.allSatisfy({ $0 == Familiar.star }) {          // zsh goes down every folder from here, or none
                if look(at, left, &budget) { return true }
                for n in all where !n.hasPrefix(".") && type(at + "/" + n) == .typeDirectory { if look(at + "/" + n, names[i...], &budget) { return true } }
            }
            let pattern = name.map { $0 == Familiar.star ? "*" : "\\*?[".contains($0) ? "\\" + String($0) : String($0) }.joined()
            for n in all where matches(pattern, n) { if look(at + "/" + n, left, &budget) { return true } }
            return false
        }
        return look("", path.split(separator: "/").map(String.init)[...], &budget)
    }

    /// Whether a search says where to look. Without that it goes through the folder it is in. A flag that may take the next word leaves it open, and open counts as no.
    private static func named(_ words: [String], _ program: String) -> Bool {
        guard program != "git" else { return false }
        let flags = words.filter { $0.hasPrefix("-") }
        return words.count - flags.count >= 2 && flags.allSatisfy { $0.range(of: "^(-[\(program == "rg" ? "nilowcvHIFsSuUNLP" : "nirRlowcvHhIFEsLP")]+|--[a-z-]+=.*|--hidden|--recursive)$", options: .regularExpression) != nil }
    }

    /// The word as a full path, `~` and `..` worked out.
    private static func place(_ word: String, from here: String) -> String {
        var w = word
        for (name, value) in [("${HOME}", NSHomeDirectory()), ("$HOME", NSHomeDirectory()), ("${PWD}", here), ("$PWD", here)] where w == name || w.hasPrefix(name + "/") { w = value + w.dropFirst(name.count); break }
        if w == "~" || w.hasPrefix("~/") { w = NSHomeDirectory() + w.dropFirst(1) } else if w.hasPrefix("~") { w = "/Users/" + w.dropFirst(1) }
        if !w.hasPrefix("/") { w = here + "/" + w }
        var names: [Substring] = []
        for n in w.split(separator: "/") where n != "." { if n == ".." { _ = names.popLast() } else { names.append(n) } }
        return "/" + names.joined(separator: "/")
    }

    /// The same disk goes by two names.
    private static func onDisk(_ path: String) -> String { under(path, "/System/Volumes/Data").map { "/" + $0 } ?? path }

    private static func hidden(_ path: String, wide: Bool) -> Bool {
        let names = path.split(separator: "/").map(String.init), rest: [String]
        if let r = under(path, NSHomeDirectory()) { rest = r.split(separator: "/").map(String.init) }
        else if names.isEmpty || fnmatch(names[0], "Users", FNM_CASEFOLD) == 0 { rest = Array(names.dropFirst(2)) }
        else { return false }
        guard let first = rest.first else { return wide }
        return first.hasPrefix(".") || fnmatch(first, "Library", FNM_CASEFOLD) == 0
    }

    /// Where a path really is, every link followed. Nil when it is not there.
    static func real(_ path: String) -> String? {
        guard !path.isEmpty, let p = realpath(path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    /// A file about to be written lies in this folder for real: the way to it is followed as far as it exists, and nothing on it is hidden.
    /// The home folder is no project, so nothing counts as inside it.
    static func within(_ file: String, _ folder: String) -> Bool { inside(file, folder) != nil }
    /// The way to it from the folder, when it is in there like that.
    static func inside(_ file: String, _ folder: String) -> String? {
        guard file.hasPrefix("/"), !file.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }), let root = real(folder), root != "/", root != real(NSHomeDirectory()) else { return nil }
        var head = file, tail: [String] = []
        while real(head) == nil {
            if type(head) != nil { return nil }                                   // there, and leads nowhere yet: a link that a write would follow to wherever it points
            tail.insert((head as NSString).lastPathComponent, at: 0); head = (head as NSString).deletingLastPathComponent; if head == "/" || head.isEmpty { return nil }
        }
        guard let top = real(head), let rest = under(tail.isEmpty ? top : top + "/" + tail.joined(separator: "/"), root), !rest.isEmpty else { return nil }
        return rest.split(separator: "/").contains { $0.hasPrefix(".") } ? nil : rest
    }

    /// The name of a file as far as it says something about the file: in a project Codex keeps, the way to the project itself does not.
    static func said(_ file: String, _ folder: String) -> String {
        guard under(onDisk(real(folder) ?? folder), trees)?.isEmpty == false else { return file }
        return under(file, folder) ?? real(folder).flatMap { under(file, $0) } ?? file
    }

    /// Where a write to `file` would really end, there already or not: from the folder on when it is in it, in full when it is not, nil when links go round.
    /// And the name it was asked under, when a link inside the folder takes it somewhere else.
    static func leads(_ file: String, _ folder: String) -> (from: String?, to: String?) {
        guard file.hasPrefix("/") else { return (nil, nil) }
        var left = file.split(separator: "/").map(String.init), at = "", links = 0
        while !left.isEmpty, links <= 40 {
            let name = left.removeFirst(), p = at + "/" + name
            if name == "." { continue }
            if name == ".." { at = (at as NSString).deletingLastPathComponent; if at == "/" { at = "" }; continue }
            guard type(p) == .typeSymbolicLink, let to = try? FileManager.default.destinationOfSymbolicLink(atPath: p) else { at = p; continue }
            links += 1; if to.hasPrefix("/") { at = "" }
            left = to.split(separator: "/").map(String.init) + left
        }
        let root = real(folder) ?? folder, end = links > 40 ? nil : real(at) ?? at, to = end.map { under(onDisk($0), onDisk(root)) ?? $0 }
        guard !file.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }), let from = under(file, folder) ?? under(file, root) else { return (nil, to) }
        return (from.split(separator: "/").joined(separator: "/").compare(to ?? "", options: fold) == .orderedSame ? nil : from, to)
    }

    /// Whether a word names a place outside `folder` that is there, or could be made there. A word nothing of which exists is a pattern or a name, not a place.
    static func leaves(_ command: String, in folder: String) -> Bool {
        guard let parts = Familiar.split(command) else { return false }
        let root = onDisk(real(folder) ?? place(folder, from: "/"))
        var heres = [root]
        for words in parts {
            guard let program = words.first, !wordsOnly.contains(program) else { continue }
            let rest = Array(words.dropFirst())
            for name in (program == "cd" ? [rest.first ?? "~"] : rest.flatMap(names)) {
                for here in heres {
                    var p = place(name, from: here), tail = ""
                    while real(p) == nil, p != "/" { tail = "/" + (p as NSString).lastPathComponent + tail; p = (p as NSString).deletingLastPathComponent }
                    if p == "/", !tail.isEmpty { continue }
                    if under(onDisk((real(p) ?? p) + tail), root) == nil { return true }
                }
            }
            if program == "cd" { heres += heres.map { let to = place(rest.first ?? "~", from: $0); return onDisk(real(to) ?? to) } }
        }
        return false
    }

    /// Each part of a word that a program may open: the word itself (after `--` even `-secret` is a file),
    /// what follows `=`, and a file glued to short flags (`-fpatterns`).
    private static func names(in w: String) -> [String] {
        guard !w.isEmpty, w != "-", w != "--" else { return [] }
        var all = [w]
        if let i = w.firstIndex(of: "=") { all.append(String(w[w.index(after: i)...])) }
        if w.hasPrefix("-"), !w.hasPrefix("--"), w.count > 2 { all += (2..<w.count).map { String(w.dropFirst($0)) } }
        return all.filter { !$0.isEmpty }
    }

    #if os(macOS)
    private static let fold: String.CompareOptions = [.caseInsensitive]          // the usual Mac disk does not tell Repo from repo
    private static let globFlags = FNM_PERIOD | FNM_CASEFOLD                      // and a shell may be told to match either
    #else
    private static let fold: String.CompareOptions = []
    private static let globFlags = FNM_PERIOD
    #endif

    /// The rest of `p` below `r`, or nil when `p` is not in `r`.
    private static func under(_ p: String, _ r: String) -> String? {
        if p.compare(r, options: fold) == .orderedSame { return "" }
        let r = r.hasSuffix("/") ? r : r + "/"
        guard let found = p.range(of: r, options: fold.union(.anchored)) else { return nil }
        return String(p[found.upperBound...])
    }

    /// Byte for byte, the way fnmatch compares, once both are spelled the same way.
    private static func matches(_ pattern: String, _ name: String, dots: Bool = false) -> Bool {
        fnmatch(pattern.precomposedStringWithCanonicalMapping, name.precomposedStringWithCanonicalMapping, dots ? globFlags & ~FNM_PERIOD : globFlags) == 0
    }

    private enum Way { case out, stays(String?) }                      // stays: and where it ends, if that is there

    private static func type(_ p: String) -> FileAttributeType? { (try? FileManager.default.attributesOfItem(atPath: p))?[.type] as? FileAttributeType }

    /// `word` read from `here`, which is real.
    private static func walk(_ word: String, from here: String, _ root: String, _ budget: inout Int) -> Way {
        let home = NSHomeDirectory(), start: String, path: String
        if word == "$HOME" || word.hasPrefix("$HOME/") { start = "/"; path = home + word.dropFirst(5) }
        else if word == "$PWD" || word.hasPrefix("$PWD/") { start = here; path = String(word.dropFirst(4)) }
        else if word == "~" || word.hasPrefix("~/") { start = "/"; path = home + word.dropFirst(1) }
        else if word.hasPrefix("~") { return .stays(nil) }                // somebody else's home, and the card says so
        else if word.hasPrefix("/") { start = "/"; path = word }
        else { start = here; path = word }
        return go(start, path.split(separator: "/").map(String.init), root, crossed: false, &budget)
    }

    /// One name at a time from `at`, as the system would: links followed, `..` taken from where the link led.
    private static func go(_ from: String, _ names: [String], _ root: String, crossed: Bool, _ budget: inout Int) -> Way {
        var at = from, crossed = crossed                                  // crossed: came through a link inside the folder
        for (i, name) in names.enumerated() where name != "." {
            budget -= 1; if budget < 0 { return .out }
            let inside = under(at, root) != nil
            if name == ".." {
                at = (at as NSString).deletingLastPathComponent
                if inside, crossed, under(at, root) == nil { return .out }          // a link and then .. : it says one place and goes to another
                continue
            }
            if name.contains("*") {
                if name.count > 1, name.allSatisfy({ $0 == "*" }), i < names.count - 1 {          // zsh goes down every folder from here
                    return !inside || tree(at, root, deep: true, &budget) ? .stays(nil) : .out
                }
                let rest = Array(names[(i + 1)...])
                guard let hits = try? FileManager.default.contentsOfDirectory(atPath: at) else { return inside && type(at) == .typeDirectory ? .out : .stays(nil) }          // ours, and we are kept out of it: a link in there could lead anywhere
                for hit in hits where matches(name, hit) {
                    if case .out = go(at, [hit] + rest, root, crossed: crossed, &budget) { return .out }
                }
                return .stays(nil)
            }
            let p = at == "/" ? "/" + name : at + "/" + name
            guard let t = type(p) else { return .stays(nil) }             // not there: nothing below it can be a link
            guard t == .typeSymbolicLink else { at = p; continue }
            guard let r = real(p) else { return inside ? .out : .stays(nil) }          // goes nowhere yet (touch would make it there), or round in a loop
            if inside, under(r, root) == nil { return .out }              // a link in the folder that leads out of it
            crossed = crossed || inside
            at = r
        }
        return .stays(at)
    }

    /// Whether what is inside a folder of ours stays ours: the names right there, and with `deep` everything below.
    private static func tree(_ dir: String, _ root: String, deep: Bool, _ budget: inout Int) -> Bool {
        guard under(dir, root) != nil else { return true }                  // not ours to judge
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return type(dir) != .typeDirectory }          // a file is fine. A folder we are kept out of may hold a link
        for n in names {
            budget -= 1; if budget < 0 { return false }
            let p = dir + "/" + n
            switch type(p) {
            case .typeSymbolicLink?:
                guard let r = real(p), under(r, root) != nil else { return false }
                if deep, type(r) == .typeDirectory, !tree(r, root, deep: true, &budget) { return false }
            case .typeDirectory? where deep:
                if !tree(p, root, deep: true, &budget) { return false }
            default: continue
            }
        }
        return true
    }
}
