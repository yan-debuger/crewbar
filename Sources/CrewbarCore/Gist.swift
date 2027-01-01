import Foundation

/// What a request comes down to, for whoever never typed a command: "push code", "permanently delete “build”". It stands above the command and never in its place.
/// It is worked out from the command alone. Whatever is not on a list here, or has a flag that is not, gets no words: none are better than wrong ones. Nothing here decides what may be allowed.
public enum Gist {
    /// How much a step matters when there is no room for all of them: it loses or sends something, it does something, it only looks, or it hardly counts.
    private enum Weight: Int { case none, looks, does, heavy }
    private struct Step { let words: String, weight: Weight; init(_ en: String, _ zh: String, _ w: Weight = .does) { words = say(en, zh); weight = w } }

    /// Nil when it cannot be said for certain.
    public static func of(_ ask: Ask) -> String? {
        if ask.care == .hidden || ask.care == .bait { return nil }          // what it says and what it does are two things there
        switch ask.kind {
        case .page: return host(ask.what.components(separatedBy: "\n")[0]).map { say("open \($0)", "打开 \($0)") }
        case .other(let tool):
            guard ask.sort == "edit", let f = ask.shown.first?.text.components(separatedBy: " \u{2192} ").last, !f.isEmpty else { return nil }
            let n = name((f as NSString).lastPathComponent); return tool == "Write" ? say("write \(n)", "写入\(n)") : say("change \(n)", "修改\(n)")
        case .command: return ask.what.utf8.count > 8192 ? nil : command(ask.what, in: ask.place.hasPrefix("~") ? NSHomeDirectory() + ask.place.dropFirst() : ask.place)
        }
    }
    /// The same, with something to fall back on, for the record.
    public static func line(_ ask: Ask) -> String {
        if let g = of(ask) { return g }
        switch ask.kind {
        case .command: return say("run a command", "运行命令")
        case .page: return say("open a page", "打开网页")
        case .other(let t):
            if changes.contains(t) { return say("change a file", "修改文件") }
            return tool(t).map { say("use “\($0.name)” from \($0.from)", "使用 \($0.from) 的“\($0.name)”") } ?? say("use “\(t)”", "使用“\(t)”")
        }
    }
    public static let changes: Set<String> = ["Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch"]
    /// A tool that came with a connector carries its name: mcp__mail__send is "send", from "mail".
    public static func tool(_ t: String) -> (name: String, from: String)? {
        guard t.hasPrefix("mcp__") else { return nil }
        let rest = t.dropFirst(5)
        guard let r = rest.range(of: "__"), r.lowerBound > rest.startIndex, r.upperBound < rest.endIndex else { return nil }
        return (String(rest[r.upperBound...]), String(rest[..<r.lowerBound]))
    }

    // MARK: Several steps

    static func command(_ s: String, in folder: String) -> String? {
        guard let parts = Familiar.split(said(s)), !parts.isEmpty else { return nil }
        if parts.count == 2, parts[1].count == 1 || parts[1].count == 2 && parts[1][1] == "-", ["sh", "bash", "zsh"].contains(parts[1][0]), parts[0][0] == "curl", let a = read(Array(parts[0].dropFirst()), "fsSLk"), a.names.count == 1, let h = host(a.names[0]) {
            return say("download a script from \(h) and run it", "从 \(h) 下载脚本并直接运行")
        }
        var steps: [Step] = []
        var here = folder
        for w in parts {
            if w[0] == "cd" {          // from here on it happens somewhere else
                guard w.count == 2, !w[1].hasPrefix("-"), !w[1].contains("$") else { return nil }
                here = w[1].hasPrefix("/") ? w[1] : w[1] == "~" || w[1].hasPrefix("~/") ? NSHomeDirectory() + w[1].dropFirst() : w[1].hasPrefix("~") ? "" : here + "/" + w[1]
                if here.isEmpty { return nil }
                continue
            }
            guard let s = step(w, here) else { return nil }
            if here != folder, s.words.contains(all) || s.words.contains(above) { return nil }          // "this folder" would be the wrong one
            if steps.last?.words != s.words { steps.append(s) }
        }
        if steps.contains(where: { $0.words == committing.words }) { steps.removeAll { $0.words == staging.words } }          // one goes with the other
        let most = steps.map(\.weight.rawValue).max() ?? 0, big = steps.filter { $0.weight.rawValue >= min(most, Weight.does.rawValue) }
        if most == Weight.none.rawValue { return nil }
        if big.count == 1 { return big[0].words }
        if most < Weight.does.rawValue { return say("look at files", "查看文件") }
        if big.count == 2 { return say("\(big[0].words), then \(big[1].words)", "\(big[0].words)，然后\(big[1].words)") }
        let heavy = big.filter { $0.weight == .heavy }.prefix(2).map(\.words)          // never left out without a word
        return heavy.isEmpty ? say("do \(big.count) things: \(big[0].words), \(big[1].words) and more", "执行 \(big.count) 步操作：\(big[0].words)、\(big[1].words)等")
            : say("do \(big.count) things, \(heavy.count == 1 ? "one" : "two") of them: \(heavy.joined(separator: ", "))", "执行 \(big.count) 步操作，其中会\(heavy.joined(separator: "、"))")
    }
    private static var all: String { say("this whole folder", "当前整个文件夹") }
    private static var above: String { say("the folder above this one", "上一级整个文件夹") }
    private static let staging = Step("stage changes", "暂存改动"), committing = Step("commit changes", "提交改动"), tests = Step("run the tests", "运行测试"), builds = Step("build the project", "构建项目"), starts = Step("start the project", "启动项目"), checks = Step("check the code", "检查代码")

    /// The way an agent writes a message of several lines. Between the quoted marks the shell fills in nothing, so it is a message like any other.
    private static func said(_ s: String) -> String {
        guard s.contains("$(cat <<"), let r = s.range(of: #"(?s)"\$\(cat <<'(\w+)'\n.*?\n\1\n\s*\)""#, options: .regularExpression) else { return s }
        let inner = s[r].split(separator: "\n", omittingEmptySubsequences: false), mark = inner[0].split(separator: "'")[1]
        guard inner.dropFirst().filter({ $0 == mark }).count == 1 else { return s }          // it ends at the first one
        return s.replacingCharacters(in: r, with: "x")
    }

    // MARK: One step

    private static func step(_ all: [String], _ here: String) -> Step? {
        var w = all
        if w[0] == "sudo" {
            w.removeFirst(); guard let f = w.first, !f.hasPrefix("-"), let s = step(w, here) else { return nil }
            return Step(s.words + " as an administrator", "以管理员身份" + s.words, .heavy)
        }
        for d in ["/usr/bin/", "/bin/", "/usr/sbin/", "/sbin/", "/opt/homebrew/bin/", "/usr/local/bin/"] where w[0].hasPrefix(d) && !w[0].dropFirst(d.count).contains("/") { w[0] = String(w[0].dropFirst(d.count)) }
        let p = w[0], a = Array(w.dropFirst())
        if p.contains("/") { let n = name((p as NSString).lastPathComponent); return Step("run \(n)", "运行\(n)") }
        switch p {
        case "echo", "printf", "pwd", "true", "sleep", "date", "which", "whoami", "uname": return p == "printf" && a.contains("-v") ? nil : Step("look at files", "查看文件", .none)
        case "cat", "head", "tail", "less", "wc", "stat": 
            let n = a.filter { !$0.hasPrefix("-") && Int($0) == nil }; if n.isEmpty { return Step("look at files", "查看文件", .none) }
            return a.contains { $0.hasPrefix("-") && (p == "stat" || $0.range(of: #"^-([a-zA-Z]|\d+|[nc]\d+)$"#, options: .regularExpression) == nil) } ? Step("look at files", "查看文件", .looks) : Step("look at \(list(n))", "查看\(list(n))", .looks)
        case "jq": return Familiar.spills(all.joined(separator: " ")) || !Familiar.check(quoted(w)) ? nil : Step("look at files", "查看文件", .looks)
        case "ls", "du", "df", "diff", "cut", "sort", "rg", "grep": return Familiar.check(quoted(w)) ? Step("look at files", "查看文件", .looks) : nil
        case "find":
            guard !a.contains(where: { $0.hasPrefix("-exec") || $0.hasPrefix("-ok") || $0.hasPrefix("-fprint") || $0.hasPrefix("-fls") }) else { return nil }
            guard a.contains("-delete") else { return Step("look for files", "查找文件", .looks) }
            let n = Array(a.prefix { !$0.hasPrefix("-") }); return n.isEmpty ? nil : Step("delete the files it finds in \(list(n))", "删除在\(list(n))里找到的文件", .heavy)
        case "rm", "unlink":
            guard let r = read(a, "rRfdvi", long: "recursive force verbose dir"), !r.names.isEmpty else { return nil }
            return Step("permanently delete \(list(r.names))", "永久删除\(list(r.names))", .heavy)
        case "rmdir": return read(a, "pv").flatMap { $0.names.isEmpty ? nil : Step("delete the empty folder \(list($0.names))", "删除空文件夹\(list($0.names))", .heavy) }
        case "mkdir": return read(a, "pv").flatMap { $0.names.isEmpty ? nil : Step("make the folder \(list($0.names))", "新建文件夹\(list($0.names))") }
        case "touch": return read(a).flatMap { $0.names.isEmpty ? nil : Step("make the file \(list($0.names))", "新建文件\(list($0.names))") }
        case "cp", "mv":
            guard let r = read(a, p == "cp" ? "rRapvnf" : "vnf"), r.names.count > 1 else { return nil }
            let to = name(r.names.last!), what = list(Array(r.names.dropLast())); return p == "cp" ? Step("copy \(what) to \(to)", "把\(what)复制到\(to)") : Step("move \(what) to \(to)", "把\(what)移到\(to)")
        case "truncate": return a.count == 3 && a[0] == "-s" && a[1] == "0" ? Step("empty \(name(a[2]))", "清空\(name(a[2]))", .heavy) : nil
        case "chmod", "chown": return read(a, "Rv").flatMap { $0.names.count < 2 ? nil : Step("change who may use \(list(Array($0.names.dropFirst())))", "更改\(list(Array($0.names.dropFirst())))的权限", .heavy) }
        case "sed":
            guard a.first == "-i" else { return nil }          // without it sed still can write, in a way that is hard to read
            let r = a.dropFirst().first == "" ? Array(a.dropFirst(2)) : Array(a.dropFirst())
            guard r.count > 1, r.allSatisfy({ !$0.hasPrefix("-") }), r[0].range(of: #"^s([/|,#])(?:(?!\1).)*\1(?:(?!\1).)*\1[gI]*$"#, options: .regularExpression) != nil else { return nil }
            return Step("change text in \(list(Array(r.dropFirst())))", "替换\(list(Array(r.dropFirst())))里的文字")
        case "kill", "pkill", "killall": return a.contains { $0 == "-l" } || a.isEmpty ? nil : Step("end a running program", "结束正在运行的程序", .heavy)
        case "open": return a.count == 1 && !a[0].hasPrefix("-") ? host(a[0]).map { Step("open \($0)", "打开 \($0)") } ?? (a[0].contains(":") ? nil : Step("open \(name(a[0]))", "打开\(name(a[0]))")) : nil
        case "python", "python3", "node", "ruby", "perl", "bash", "sh", "zsh": return script(p, a)
        case "pytest", "jest", "vitest", "rspec": return p == "vitest" && a.first == "init" ? nil : tests
        case "eslint", "prettier", "ruff", "mypy", "tsc":
            if Familiar.check(quoted(w)) { return checks }
            return p != "tsc" && a.contains { ["--fix", "--write", "-w", "format"].contains($0) } ? Step("tidy up the code", "整理代码") : nil
        case "swift", "cargo", "go":
            switch a.first { case "test": return tests; case "build": return builds; case "run": return p == "go" && a.dropFirst().first != "." ? nil : starts; case "check", "clippy", "vet": return checks; default: return nil }
        case "make":
            guard let r = read(a.filter { $0.range(of: #"^-j\d*$"#, options: .regularExpression) == nil }), !r.names.contains(where: { $0.contains("=") }) else { return nil }
            return r.names.isEmpty || r.names == ["build"] ? builds : r.names == ["test"] ? tests : nil
        case "npm", "pnpm", "yarn", "bun": return packed(p, a)
        case "npx", "bunx": let r = a.first == "-y" || a.first == "--yes" ? Array(a.dropFirst()) : a; return r.first.flatMap { $0.hasPrefix("-") ? nil : Step("run \(name($0))", "运行\(name($0))") }
        case "pip", "pip3": return python(a)
        case "uv": return a.first == "pip" ? python(Array(a.dropFirst())) : nil
        case "brew":
            guard let sub = a.first, let r = read(Array(a.dropFirst()), "", long: "cask formula"), !r.names.isEmpty else { return nil }
            return sub == "install" ? Step("install \(list(r.names))", "安装\(list(r.names))") : sub == "upgrade" ? Step("update \(list(r.names))", "更新\(list(r.names))") : sub == "uninstall" ? Step("remove \(list(r.names))", "卸载\(list(r.names))", .heavy) : nil
        case "curl": return curl(a)
        case "scp":
            guard let r = read(a, "rpqC"), r.names.count > 1 else { return nil }
            let from = Array(r.names.dropLast()), to = r.names.last!
            if let h = machine(to), from.allSatisfy({ machine($0) == nil }) { return Step("send \(list(from)) to \(h)", "把\(list(from))发送到 \(h)", .heavy) }
            return machine(to) == nil ? machine(from[0]).map { Step("copy files from \($0)", "从 \($0) 复制文件") } : nil
        case "gh": return github(a)
        case "git": return git(a, here)
        default: return nil
        }
    }

    private static func git(_ all: [String], _ here: String) -> Step? {
        guard let sub = all.first, !sub.hasPrefix("-") else { return nil }
        let a = Array(all.dropFirst()), looks = Step("look at the project’s history", "查看代码的改动和记录", .looks)
        func drops(_ n: [String]) -> Step { Step("discard changes in \(list(n))", "丢弃\(list(n))里没提交的改动", .heavy) }
        func there(_ n: String) -> Bool { n == "." || n.contains("*") || (try? FileManager.default.attributesOfItem(atPath: n.hasPrefix("/") ? n : here + "/" + n)) != nil }          // a file goes back to what it was, a branch is switched to, and only the disk can tell them apart
        switch sub {
        case "status", "diff", "log", "show", "blame", "shortlog", "rev-parse", "ls-files", "describe": return Familiar.check(quoted(["git"] + all)) ? looks : nil
        case "add": return read(a, "Aupv", long: "all update patch verbose") == nil ? nil : staging
        case "commit":
            guard let r = read(a, "aqsv", taking: "m", long: "all amend no-edit no-verify quiet signoff verbose allow-empty", valued: "message") else { return nil }
            return r.flags.contains("amend") ? Step("rewrite the last commit", "改写上一次提交", .heavy) : committing
        case "push":
            guard let r = read(a, "fudqv", long: "force force-with-lease delete set-upstream tags follow-tags no-verify quiet verbose") else { return nil }
            let what = r.names.dropFirst(), far = r.names.first.flatMap { $0.contains(":") || $0.contains("/") ? machine($0) ?? "" : nil }
            if far == "" { return nil }          // not a name, and no address we can read
            if r.flags.contains("f") || r.flags.contains("force") || r.flags.contains("force-with-lease") || what.contains(where: { $0.hasPrefix("+") }) { return Step("overwrite the code on \(far ?? "the server")", "强行推送，覆盖\(far.map { " \($0) 上" } ?? "远端")的代码", .heavy) }
            let gone = r.flags.contains("d") || r.flags.contains("delete") ? Array(what) : what.filter { $0.hasPrefix(":") }.map { String($0.dropFirst()) }
            if !gone.isEmpty { return Step("delete \(list(gone)) on \(far ?? "the server")", "删除\(far.map { " \($0) 上" } ?? "远端")的\(list(gone))", .heavy) }
            return far.map { Step("push code to \($0)", "把代码推送到 \($0)", .heavy) } ?? Step("push code", "推送代码", .heavy)
        case "pull", "fetch":
            guard let r = read(a, "qvpt", long: "rebase no-rebase ff-only all tags prune autostash quiet verbose"), !(r.names.first?.contains(":") ?? false) else { return nil }
            return sub == "pull" ? Step("get the latest code", "拉取最新代码") : Step("check the server for new code", "获取远端的更新")
        case "checkout":
            if let i = a.firstIndex(of: "--") { let n = Array(a[(i + 1)...]); return i < 2 && !(a.first!.hasPrefix("-") && i > 0) && !n.isEmpty ? drops(n) : nil }
            if a.first == "-b" { return a.count == 2 || a.count == 3 && !a[2].hasPrefix("-") ? branch(a[1]) : nil }
            guard !a.isEmpty, a.allSatisfy({ !$0.hasPrefix("-") }) else { return nil }
            return a.count > 1 ? drops(there(a[0]) ? a : Array(a.dropFirst())) : there(a[0]) ? drops(a) : Step("switch to \(name(a[0]))", "切换到\(name(a[0]))")
        case "switch":
            if a.first == "-c" { return a.count == 2 || a.count == 3 && !a[2].hasPrefix("-") ? branch(a[1]) : nil }
            return a.count == 1 && !a[0].hasPrefix("-") ? Step("switch to the branch \(name(a[0]))", "切换到分支\(name(a[0]))") : nil
        case "restore":
            guard let r = read(a, "SW", taking: "s", long: "staged worktree", valued: "source"), !r.names.isEmpty else { return nil }
            return (r.flags.contains("S") || r.flags.contains("staged")) && !r.flags.contains("W") && !r.flags.contains("worktree") ? Step("unstage changes", "取消暂存") : drops(r.names)
        case "reset":
            guard let r = read(a, "q", long: "hard soft mixed quiet"), r.names.count < 2 else { return nil }
            let to = r.names.first.flatMap { $0 == "HEAD" ? nil : $0 }
            if r.flags.contains("hard") { return to.map { Step("discard all changes and go back to \(name($0))", "丢弃所有没提交的改动，回到\(name($0))", .heavy) } ?? Step("discard all changes", "丢弃所有没提交的改动", .heavy) }
            return to == nil ? Step("unstage changes", "取消暂存") : to!.range(of: #"^HEAD(~\d*|\^)$"#, options: .regularExpression) != nil ? Step("undo the last commits and keep the changes", "撤回最近的提交，保留改动") : nil
        case "clean": return read(a, "fdxXq", long: "force quiet").flatMap { ($0.flags.contains("f") || $0.flags.contains("force")) ? Step("delete files Git doesn’t keep track of", "删除没有纳入 Git 的文件", .heavy) : nil }
        case "stash":
            switch a.first {
            case "drop": return a.count < 3 ? Step("delete a set of changes put aside", "删除一份收起来的改动", .heavy) : nil
            case "clear": return a.count == 1 ? Step("delete all changes put aside", "删除所有收起来的改动", .heavy) : nil
            case "pop", "apply": return a.count < 3 && !a.dropFirst().contains { $0.hasPrefix("-") } ? Step("bring back changes put aside", "取回收起来的改动") : nil
            case "list", "show": return looks
            default: return a.isEmpty || a[0] == "push" && read(Array(a.dropFirst()), "u", taking: "m", long: "include-untracked", valued: "message") != nil || read(a, "u", long: "include-untracked")?.names.isEmpty == true ? Step("put changes aside", "先把改动收起来") : nil
            }
        case "branch":
            if Familiar.check(quoted(["git"] + all)), a.isEmpty || a.contains(where: { $0.hasPrefix("-") }) { return looks }
            guard let r = read(a, "dDq", long: "delete"), !r.names.isEmpty else { return nil }
            return !r.flags.isDisjoint(with: ["d", "D", "delete"]) ? Step("delete the branch \(list(r.names))", "删除分支\(list(r.names))", .heavy) : r.flags.isEmpty && r.names.count < 3 ? branch(r.names[0]) : nil
        case "merge": return read(a, "", long: "no-ff ff-only squash no-edit").flatMap { $0.names.count == 1 ? Step("merge \(name($0.names[0]))", "合并\(name($0.names[0]))") : nil }
        case "revert": return read(a, "", long: "no-edit").flatMap { $0.names.count == 1 ? Step("undo the commit \(name($0.names[0]))", "撤销提交\(name($0.names[0]))") : nil }
        case "remote":
            if a.isEmpty || a == ["-v"] { return looks }
            if a.count == 3, a[0] == "set-url" { return Step("change where \(name(a[1])) points to", "更改远端\(name(a[1]))的地址", .heavy) }
            return nil
        case "clone": return read(a, "q", taking: "b", long: "recursive recurse-submodules single-branch", valued: "depth branch").flatMap { $0.names.first.flatMap(machine) }.map { Step("download code from \($0)", "从 \($0) 下载代码") }
        case "init": return read(a, "q").map { _ in Step("make a new repository", "新建代码仓库") }
        default: return nil
        }
    }
    private static func branch(_ n: String) -> Step? { n.hasPrefix("-") ? nil : Step("make the branch \(name(n))", "新建分支\(name(n))") }

    private static func packed(_ p: String, _ a: [String]) -> Step? {
        guard let sub = a.first else { return p == "yarn" ? Step("install what the project needs", "安装项目依赖") : nil }
        let rest = Array(a.dropFirst())
        func names() -> [String]? { read(rest, "DSgEPOs", long: "save-dev save save-exact global silent no-audit no-fund legacy-peer-deps frozen-lockfile prefer-offline exact")?.names }
        switch sub {
        case "test", "t": return tests
        case "start": return starts
        case "ls", "list", "outdated": return Step("look at what is installed", "查看已安装的依赖", .looks)
        case "run":
            guard let s = rest.first, !s.hasPrefix("-"), s != "env" else { return nil }
            return s == "test" ? tests : s == "build" ? builds : s == "start" ? starts : Step("run the project’s \(name(s))", "运行项目里的\(name(s))")
        case "install", "i", "add", "ci": return names().map { $0.isEmpty ? Step("install what the project needs", "安装项目依赖") : Step("install \(list($0))", "安装\(list($0))") }
        case "uninstall", "remove", "rm": return names().flatMap { $0.isEmpty ? nil : Step("remove \(list($0))", "卸载\(list($0))", .heavy) }
        case "publish": return rest.isEmpty || rest == ["--access", "public"] || rest == ["--access=public"] ? Step("publish the package", "公开发布软件包", .heavy) : nil
        default: return nil
        }
    }
    private static func python(_ a: [String]) -> Step? {
        switch a.first {
        case "install":
            guard let r = read(Array(a.dropFirst()), "Uq", taking: "re", long: "upgrade user quiet break-system-packages", valued: "requirement"), !r.values.values.joined().contains(where: { $0.contains(":") }) else { return nil }
            return r.names.isEmpty ? Step("install what the project needs", "安装项目依赖") : Step("install \(list(r.names))", "安装\(list(r.names))")
        case "uninstall": return read(Array(a.dropFirst()), "y", long: "yes").flatMap { $0.names.isEmpty ? nil : Step("remove \(list($0.names))", "卸载\(list($0.names))", .heavy) }
        default: return nil
        }
    }
    private static func script(_ p: String, _ all: [String]) -> Step? {
        var a = all; if p.hasPrefix("python") { while let f = a.first, ["-u", "-I", "-B"].contains(f) { a.removeFirst() } }
        guard let f = a.first else { return nil }
        if f == "-m", p.hasPrefix("python"), a.count > 1 { return a[1] == "pytest" ? tests : a[1] == "pip" ? python(Array(a.dropFirst(2))) : nil }
        let tongue = ["python": "Python", "python3": "Python", "node": "JavaScript", "ruby": "Ruby", "perl": "Perl"][p]
        if f == (p.hasPrefix("python") ? "-c" : "-e"), let tongue { return Step("run some \(tongue) code", "运行一段 \(tongue) 代码") }
        return f.hasPrefix("-") ? nil : Step("run the script \(name((f as NSString).lastPathComponent))", "运行脚本\(name((f as NSString).lastPathComponent))")
    }
    private static func curl(_ a: [String]) -> Step? {
        guard let r = read(a, "fsSLkiIvO", taking: "HXdFTou", long: "fail silent show-error location insecure include head verbose compressed json", valued: "header request data data-raw data-binary data-urlencode form form-string upload-file output user max-time connect-timeout retry"),
              !r.flags.contains("json"), r.names.count == 1, let h = host(r.names[0]) else { return nil }
        let how = (r.values["X"] ?? r.values["request"])?.last?.uppercased()
        if how == "DELETE" { return Step("tell \(h) to delete something", "让 \(h) 删除数据", .heavy) }
        if !r.flags.isDisjoint(with: ["d", "F", "T", "data", "data-raw", "data-binary", "data-urlencode", "form", "form-string", "upload-file"]) || how != nil && how != "GET" && how != "HEAD" { return Step("send data to \(h)", "向 \(h) 发送数据", .heavy) }
        if let f = (r.values["o"] ?? r.values["output"])?.last, f != "-", f != "/dev/null" { return Step("download from \(h) into \(name(f))", "从 \(h) 下载，存成\(name(f))") }          // it may take the place of a file
        return Step("download from \(h)", "从 \(h) 下载内容")
    }
    private static func github(_ a: [String]) -> Step? {
        if Familiar.check(quoted(["gh"] + a)) { return Step("look at GitHub", "查看 GitHub 上的内容", .looks) }
        guard a.count > 1 else { return nil }
        let n = a.count > 2 && !a[2].hasPrefix("-") ? a[2] : nil
        switch (a[0], a[1]) {
        case ("repo", "delete"): return n.map { Step("delete the GitHub repository \(name($0))", "删除 GitHub 仓库\(name($0))", .heavy) }
        case ("repo", "create"): return Step("make a repository on GitHub", "在 GitHub 上新建仓库", .heavy)
        case ("pr", "create"): return Step("open a pull request on GitHub", "在 GitHub 上提交合并请求", .heavy)
        case ("pr", "merge"): return Step("merge a pull request on GitHub", "在 GitHub 上合并代码", .heavy)
        case ("pr", "comment"), ("issue", "comment"), ("pr", "review"): return Step("write a comment on GitHub", "在 GitHub 上发表评论", .heavy)
        case ("issue", "create"): return Step("open an issue on GitHub", "在 GitHub 上新建问题", .heavy)
        case ("release", "create"): return Step("publish a release on GitHub", "在 GitHub 上发布新版本", .heavy)
        default: return nil
        }
    }

    // MARK: Words and names

    /// Names and flags, when every flag is one of these. A letter in `taking` and a long one in `valued` take what comes after.
    private static func read(_ w: [String], _ alone: String = "", taking: String = "", long: String = "", valued: String = "") -> (names: [String], flags: Set<String>, values: [String: [String]])? {
        let long = Set(long.split(separator: " ").map(String.init)), valued = Set(valued.split(separator: " ").map(String.init))
        var names: [String] = [], flags: Set<String> = [], values: [String: [String]] = [:], i = 0
        func next(_ f: String) -> Bool { guard i < w.count else { return false }; values[f, default: []].append(w[i]); i += 1; return true }
        while i < w.count {
            let x = w[i]; i += 1
            if x == "--" { names += w[i...]; break }
            if !x.hasPrefix("-") || x == "-" { names.append(x); continue }
            if x.hasPrefix("--") {
                let parts = x.dropFirst(2).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init); flags.insert(parts[0])
                if valued.contains(parts[0]) { if parts.count > 1 { values[parts[0], default: []].append(parts[1]) } else if !next(parts[0]) { return nil } } else if !long.contains(parts[0]) || parts.count > 1 { return nil }
                continue
            }
            let letters = Array(x.dropFirst())
            for (k, c) in letters.enumerated() {
                flags.insert(String(c))
                if taking.contains(c) { if k < letters.count - 1 { values[String(c), default: []].append(String(letters[(k + 1)...])) } else if !next(String(c)) { return nil }; break }
                guard alone.contains(c) else { return nil }
            }
        }
        return (names, flags, values)
    }
    /// Back into one line, for the lists in Familiar. A word with a quote in it is none of theirs.
    private static func quoted(_ w: [String]) -> String { w.map { $0.contains("'") ? "$" : $0.range(of: #"^[\w./:=@%+,~*-]+$"#, options: .regularExpression) != nil ? $0 : "'\($0)'" }.joined(separator: " ") }

    private static func list(_ n: [String]) -> String {
        n.count == 1 ? name(n[0]) : n.count == 2 ? name(n[0]) + say(" and ", "和") + name(n[1]) : say("\(name(n[0])) and \(n.count - 1) more", "\(name(n[0]))等 \(n.count) 项")
    }
    /// A name in quotes. The places that matter most are called what they are, and a long name keeps both its ends.
    private static func name(_ raw: String) -> String {
        let n = raw.count > 1 && raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        switch n {
        case "/", "/*": return say("everything on this Mac", "这台 Mac 上的所有内容")
        case "~", "$HOME", "~/*", "$HOME/*", NSHomeDirectory(): return say("your whole home folder", "整个个人文件夹")
        case ".", "$PWD", "*", "./*": return all
        case "..": return above
        default: let s = Ask.visible(Ask.short(n), strict: true).0; return "“" + (s.count > 36 ? s.prefix(16) + "…" + s.suffix(18) : s) + "”"
        }
    }
    private static func host(_ s: String) -> String? {
        guard s.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil, let h = URL(string: s)?.host, h.range(of: #"^[A-Za-z0-9.-]{1,60}$"#, options: .regularExpression) != nil else { return nil }
        return h.lowercased()
    }
    /// Another computer, the way git and scp write it: an address, or a name before a colon.
    private static func machine(_ s: String) -> String? {
        if s.contains("://") { return host(s.replacingOccurrences(of: "^ssh://", with: "https://", options: .regularExpression)) }
        guard let i = s.firstIndex(of: ":"), !s[..<i].contains("/") else { return nil }
        return host("https://" + s[..<i])
    }

    /// For the record: what looks like a key or a password is covered up.
    static func covered(_ s: String) -> String {
        var s = s
        for (p, t) in [(#"(?i)\b(bearer|basic)\s+[^\s"']+"#, "$1 •••"), (#"(?i)([\w-]*(?:api[_-]?key|token|secret|passw(?:or)?d|access[_-]?key)["']?\s*[=:]\s*)("[^"]*"|'[^']*'|[^\s"'&;|]+)"#, "$1•••"), (#"(?i)(--?(?:password|token|secret|api-key|with-token))(\s+)[^\s-][^\s]*"#, "$1$2•••"),
                       (#"(://[^/\s:@]+:)[^/\s@]+@"#, "$1•••@"), (#"(\s-u\s*[^\s:]+:)\S+"#, "$1•••"), (#"\b(sk-|gh[pousr]_|github_pat_|xox[a-z]-|AKIA|AIza|glpat-|hf_)[\w-]+"#, "$1•••")] {
            s = s.replacingOccurrences(of: p, with: t, options: .regularExpression)
        }
        return s
    }
}
