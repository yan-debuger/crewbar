import Foundation

/// What you allow time after time with a click, and never refuse, is asked less often and in the end no more.
/// One no, and it is asked every time again. Whatever is marked on its card is asked every time, always.
public struct Habit: Codable, Equatable {
    public var yes = 0                                         // allowed by hand, in a row
    public var since = 0                                       // let through since it was last asked
    public var passed = 0                                      // let through in all
    public var asked: Date?                                    // when it was last put to you
    public var out: Bool?                                      // it sends something off this Mac, so it is never left unasked for good
    public init() {}

    /// Asked every time, every second time, every fourth, and then not at all: 0.
    public var every: Int { yes < 3 ? 1 : yes < 5 ? 2 : yes < 7 || out == true ? 4 : 0 }
    /// What leaves this Mac for others to see. Asked less with time like the rest, but every fourth time at the least.
    public static func sends(_ sort: String) -> Bool { sort.components(separatedBy: ", ").contains("git push") }
    /// Even what is no longer asked comes up once in a while, so that it stays your decision.
    public static let recall: TimeInterval = 30 * 86400

    /// Whether this one is asked. One that is not counts as let through.
    public mutating func asks(now: Date = Date()) -> Bool {
        let e = every
        if e == 1 { return true }
        if e == 0 ? now.timeIntervalSince(asked ?? .distantPast) < Self.recall : since < e - 1 { since += 1; passed += 1; return false }
        return true
    }

    /// Your answer on the card. Says how often it is asked from now on, when that has just changed.
    public mutating func answered(_ allowed: Bool, out: Bool = false, now: Date = Date()) -> Int? {
        let was = every
        if allowed { yes += 1; since = 0; asked = now; self.out = out ? true : nil } else { self = Habit() }
        return every == was ? nil : every
    }

    private static let plain: [String: (String, String)] = {
        var d: [String: (String, String)] = ["read": ("looking at files", "查看文件"), "edit": ("editing files", "修改文件"), "rsync": ("copying files", "复制文件"), "mkdir": ("making folders", "新建文件夹"), "touch": ("making files", "新建文件"),
            "git push": ("pushing code", "推送代码"), "git commit": ("committing changes", "提交改动"), "git add": ("staging changes", "暂存改动"), "git pull": ("pulling code", "拉取代码"), "git fetch": ("fetching updates", "获取远端更新"),
            "git switch": ("switching branches", "切换分支"), "git checkout": ("making a branch", "新建分支"), "git branch": ("listing branches", "查看分支"), "git tag": ("tagging a version", "标记版本"), "git stash": ("setting changes aside", "暂存现场"), "git remote": ("listing remotes", "查看远端")]
        for k in ["npm test", "pnpm test", "yarn test", "bun test", "swift test", "cargo test", "go test", "pytest", "jest", "vitest", "rspec", "make test"] { d[k] = ("running the tests", "运行测试") }
        for k in ["swift build", "cargo build", "go build", "make", "make build", "npm run build", "pnpm run build", "yarn run build", "bun run build"] { d[k] = ("building the project", "构建项目") }
        for k in ["eslint", "ruff check", "prettier", "mypy", "tsc", "cargo clippy", "cargo check", "go vet"] { d[k] = ("checking the code", "检查代码") }
        for k in ["npm start", "pnpm start", "yarn start", "bun start", "cargo run"] { d[k] = ("starting the project", "启动项目") }
        return d
    }()
    /// A kind in everyday words, for whoever never typed a command.
    public static func name(_ sort: String) -> String {
        if sort.hasPrefix("page ") { return say("opening \(sort.dropFirst(5))", "打开 \(sort.dropFirst(5))") }
        var seen: [String] = []
        for k in sort.components(separatedBy: ", ") { let n = plain[k].map { say($0.0, $0.1) } ?? say("running \(k)", "运行 \(k)"); if !seen.contains(n) { seen.append(n) } }
        return seen.joined(separator: say(", ", "、"))
    }
    /// What the card says after an answer that changed how often it asks.
    public static func next(_ every: Int) -> String {
        every == 0 ? say("Won’t ask about this again", "以后不再询问这类操作") : every == 1 ? say("Will ask every time again", "以后每次都会询问") : every == 2 ? say("Will ask every other time", "以后每两次询问一次") : say("Will ask every fourth time", "以后每四次询问一次")
    }
}
