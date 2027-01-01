import Foundation

/// One limit of a plan: five hours, a week, or a model with a limit of its own.
public struct Limit: Equatable, Identifiable {
    public var id = ""                                                        // its place in the answer: two may look alike
    public var name: String, left: Double, resets: Date?, main: Bool          // left 0...1. main: it holds for everything the agent does, not for some models only
    public var lasts: TimeInterval?                                           // how long it runs from one reset to the next
    public init(_ name: String, _ left: Double, resets: Date?, main: Bool = true, lasts: TimeInterval? = nil) { (self.name, self.left, self.resets, self.main, self.lasts) = (name, min(max(left, 0), 1), resets, main, lasts) }

    /// When it runs out if you go on as you have since the last reset. Only when that is clearly before the next one, and there is enough behind you to go by.
    public func gone(read: Date?, at now: Date = Date()) -> Date? {
        guard let lasts, let resets, let read, resets > now, left > 0, !Agent.stale(read, resets, now) else { return nil }
        let since = read.timeIntervalSince(resets) + lasts, used = 1 - left
        guard since >= lasts * 0.1, since <= lasts, used >= 0.1 else { return nil }
        let end = read + left / used * since
        return end > now + 300 && end < resets - lasts * 0.05 ? end : nil
    }
}

/// What an agent's own program says is left. Crewbar asks the program and never sees a password or a key.
public struct Reading: Equatable {
    public var limits: [Limit], tokens: Int?, at: Date                        // tokens: used today
    public init(_ limits: [Limit], tokens: Int? = nil, at: Date = Date()) {
        (self.limits, self.tokens, self.at) = (limits, tokens, at)
        for i in self.limits.indices { self.limits[i].id = "\(i)" }
    }

    static func span(_ minutes: Int) -> String {
        switch minutes {
        case 10080: say("Weekly", "每周")
        case 43200...44640: say("Monthly", "每月")
        case let m where m % 1440 == 0: say("\(m / 1440)-day", "\(m / 1440) 天")
        case let m where m % 60 == 0: say("\(m / 60)-hour", "\(m / 60) 小时")
        default: say("\(minutes)-minute", "\(minutes) 分钟")
        }
    }

    // MARK: Codex, `codex app-server`

    /// What to send, one line each. The program answers in any order.
    public static let askCodex = [#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"crewbar","title":"Crewbar","version":"0.1"}}}"#, #"{"method":"initialized"}"#,
                                  #"{"id":2,"method":"account/rateLimits/read"}"#, #"{"id":3,"method":"account/usage/read"}"#].map { $0 + "\n" }.joined()
    private static func replies(_ out: Data) -> [Int: [String: Any]] {
        var all: [Int: [String: Any]] = [:]
        for l in out.split(separator: 10) { if let d = (try? JSONSerialization.jsonObject(with: l)) as? [String: Any], let id = d["id"] as? Int, d["method"] == nil { all[id] = d } }
        return all
    }
    public static func codexIsDone(_ out: Data) -> Bool { let r = replies(out); return r[2] != nil && r[3] != nil }
    public static func codex(_ out: Data, at now: Date = Date()) -> Reading? {
        let r = replies(out)
        guard let d = r[2]?["result"] as? [String: Any], let own = d["rateLimits"] as? [String: Any] else { return nil }
        func windows(_ x: [String: Any], _ name: String?) -> [Limit] {
            ["primary", "secondary"].compactMap { k in
                guard let w = x[k] as? [String: Any], let used = (w["usedPercent"] as? NSNumber)?.doubleValue else { return nil }
                let span = (w["windowDurationMins"] as? NSNumber).map { Self.span($0.intValue) }
                return Limit([name, span].compactMap { $0 }.joined(separator: say(", ", "，")), 1 - used / 100, resets: (w["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }, main: name == nil, lasts: (w["windowDurationMins"] as? NSNumber).map { $0.doubleValue * 60 })
            }
        }
        var all = windows(own, nil)
        for (id, x) in (d["rateLimitsByLimitId"] as? [String: [String: Any]] ?? [:]).sorted(by: { $0.key < $1.key }) where id != own["limitId"] as? String ?? "codex" { all += windows(x, x["limitName"] as? String ?? id) }
        guard !all.isEmpty else { return nil }
        let days = (r[3]?["result"] as? [String: Any])?["dailyUsageBuckets"] as? [[String: Any]]
        let today = { let c = Calendar.current.dateComponents([.year, .month, .day], from: now); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }()
        return Reading(all, tokens: (days?.last { $0["startDate"] as? String == today }?["tokens"] as? NSNumber)?.intValue, at: now)
    }

    // MARK: Antigravity, `agy usage --json`

    public static func antigravity(_ out: Data, at now: Date = Date()) -> Reading? {
        guard let d = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any],
              let groups = (((d["command"] as? [String: Any])?["data"] as? [String: Any]) ?? d)["groups"] as? [[String: Any]] else { return nil }
        let dates = ISO8601DateFormatter(), finer = ISO8601DateFormatter(); finer.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let all = groups.enumerated().flatMap { i, g in (g["buckets"] as? [[String: Any]] ?? []).compactMap { b -> Limit? in
            guard let left = (b["remaining_fraction"] as? NSNumber)?.doubleValue else { return nil }
            let w = b["window"] as? String ?? "", span = w == "weekly" ? span(10080) : w == "5h" ? span(300) : w
            let name = (g["name"] as? String ?? "").replacingOccurrences(of: " models", with: "", options: .caseInsensitive)
            return Limit([name, span].filter { !$0.isEmpty }.joined(separator: say(", ", "，")), left, resets: (b["reset_time"] as? String).flatMap { dates.date(from: $0) ?? finer.date(from: $0) }, main: i == 0, lasts: w == "weekly" ? 7 * 86400 : w == "5h" ? 5 * 3600 : nil)          // its own models come first, the guests have limits of their own
        } }
        return all.isEmpty ? nil : Reading(all, at: now)
    }

    public static let screen = (rows: Screen.rows, columns: Screen.columns)

    // MARK: Cursor, `/usage` typed into `cursor-agent`

    /// It only answers on a terminal's screen. What to type next goes by what that shows right now and never by what it showed before. Nothing when it is not a screen we know: then we wait, and give up.
    public static func typeCursor(_ out: Data, typed: [String], in folder: String) -> String? {
        let lines = Screen(out).lines, arrows = lines.filter { $0.hasPrefix("→") }
        if let ask = lines.lastIndex(of: "▶ [a] Trust this workspace") {          // once answered it stays above, without the pointer
            // It has to ask about the empty folder of ours that it runs in: that path, whole, is what stands right above the choices.
            let above = lines[..<ask].reversed().drop { $0.isEmpty }.prefix { !$0.isEmpty }.reversed().joined()
            return typed.isEmpty && above == folder ? "a" : nil
        }
        if !typed.contains("/usage") { return arrows.count == 1 && arrows[0].hasPrefix("→ Plan, search, build") ? "/usage" : nil }          // the empty prompt, with nothing in front of it
        // Return only while its menu is open on that very command. Anywhere else the word would go to a model as a question and spend your allowance.
        return typed.last == "/usage" && arrows.count == 2 && arrows[0] == "→ /usage" && arrows[1].hasPrefix("→ /usage ") && arrows[1].hasSuffix("Show plan and on-demand usage") ? "\r" : nil
    }
    public static func cursorIsDone(_ out: Data) -> Bool { let s = Screen(out).lines; return ["View in dashboard", "Not logged in", "Failed to load usage data", "Usage details are not available"].contains { w in s.contains { $0.hasPrefix(w) } } }
    public static func cursor(_ out: Data, at now: Date = Date()) -> Reading? {
        let lines = Screen(out).lines
        guard let top = lines.lastIndex(where: { $0.hasPrefix("Usage • ") }) else { return nil }
        let text = lines[top...].joined(separator: "\n")
        func find(_ p: String) -> String? {
            guard let m = try! NSRegularExpression(pattern: p, options: .anchorsMatchLines).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            return Range(m.range(at: 1), in: text).map { String(text[$0]) }
        }
        let ends = find(#"\bResets ([A-Z][a-z]{2} \d{1,2})\b"#).flatMap { date($0 + " at 12am", nil, now) }          // it gives the day and no hour
        let all = [("Included", true), ("Auto", false), ("API", false)].compactMap { name, main -> Limit? in
            guard let used = find("^\\s*\(name)\\s+([\\d.]+)% used").flatMap(Double.init) else { return nil }
            return Limit(main ? span(43200) : "\(name)\(say(", ", "，"))\(span(43200))", 1 - used / 100, resets: ends, main: main)
        }
        return all.contains(where: \.main) ? Reading(all, at: now) : nil
    }

    // MARK: Claude Code, `claude -p /usage`

    public static func claude(_ out: Data, at now: Date = Date()) -> Reading? {
        guard let d = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any], let text = d["result"] as? String else { return nil }
        let line = try! NSRegularExpression(pattern: #"^Current (session|week)(?: \(([^)]+)\))?: ([\d.]+)% used(?:.*?resets ([^(\n]+?)(?: \(([^)]+)\))?)?\s*$"#, options: .anchorsMatchLines)
        let all = line.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m -> Limit? in
            func s(_ i: Int) -> String? { Range(m.range(at: i), in: text).map { String(text[$0]) } }
            guard let used = s(3).flatMap(Double.init) else { return nil }
            let what = s(2), everything = what == nil || what == "all models", span = s(1) == "session" ? span(300) : span(10080)
            return Limit(everything ? span : "\(what!)\(say(", ", "，"))\(span)", 1 - used / 100, resets: s(4).flatMap { date($0, s(5), now) }, main: everything, lasts: s(1) == "session" ? 5 * 3600 : 7 * 86400)
        }
        return all.isEmpty ? nil : Reading(all, at: now)
    }
    /// "Dec 28 at 4pm" or "4:30pm": the next time it is that late, where the zone says.
    static func date(_ s: String, _ zone: String?, _ now: Date) -> Date? {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = c; f.timeZone = c.timeZone
        for (format, daily) in [("MMM d 'at' h:mma", false), ("MMM d 'at' ha", false), ("h:mma", true), ("ha", true)] {
            f.dateFormat = format
            guard let d = f.date(from: s.trimmingCharacters(in: .whitespaces)) else { continue }
            let parts = c.dateComponents(daily ? [.hour, .minute] : [.month, .day, .hour, .minute], from: d)
            return c.nextDate(after: now.addingTimeInterval(-3600), matching: parts, matchingPolicy: .nextTime)          // one that has just passed is still that one
        }
        return nil
    }

    // MARK: Doubao, the bars on its quota page

    /// Each bar says "标准套餐 已用 9,000/9,000". They are spent one after the other, so what counts is all of them together.
    public static func page(_ bars: [String], at: Date = Date()) -> Reading? {
        var used = 0.0, all = 0.0
        for b in bars {
            guard let m = b.firstMatch(of: #/已用\s*([\d,]+(?:\.\d+)?)\s*\/\s*([\d,]+(?:\.\d+)?)\s*$/#) else { continue }
            guard let u = Double(m.1.replacing(",", with: "")), let a = Double(m.2.replacing(",", with: "")), a > 0 else { continue }
            used += min(u, a); all += a
        }
        return all > 0 ? page(left: 1 - used / all, at: at) : nil
    }
    public static func page(left: Double, at: Date) -> Reading { Reading([Limit(say("In total", "全部额度"), left, resets: nil)], at: at) }

    // MARK: together

    /// Puts what the programs said beside what the feeds said. The program knows best. A feed counts when it is much later: the program has stopped answering then. An agent nobody wrote a feed for gets its line here.
    public static func fill(_ agents: [Agent], with said: [String: Reading]) -> [Agent] {
        var all = agents
        for (id, r) in said.sorted(by: { $0.key < $1.key }) {
            guard let who = Tool.all.first(where: { $0.id == id }) else { continue }
            if !all.contains(where: { $0.id == id }) {
                var a = Agent(id: id, name: who.name, app: who.app); a.blind = true
                all.insert(a, at: id == "claude" ? 0 : all.firstIndex(where: \.loose) ?? all.count)
            }
            let i = all.firstIndex { $0.id == id }!
            if let read = all[i].read, read > r.at, !all[i].limits.isEmpty || read.timeIntervalSince(r.at) > 1800 { all[i].tokens = r.tokens ?? all[i].tokens; continue }
            all[i].limits = r.limits; if all[i].found { all[i].name = who.name; all[i].found = false }; all[i].tokens = r.tokens ?? all[i].tokens
            if let l = all[i].tightest {
                all[i].left = l.left; all[i].resets = l.resets; all[i].read = r.at
            }
        }
        return all
    }
}

extension Agent {
    /// The limit that will stop you first. One for some models only counts when there is no other.
    public var tightest: Limit? { Self.tightest(limits) }
    static func tightest(_ all: [Limit]) -> Limit? { all.filter(\.main).min { $0.left < $1.left } ?? all.min { $0.left < $1.left } }
}

/// "714 million", short enough for a line.
public func amount(_ n: Int) -> String {
    let x = Double(n)
    func cut(_ v: Double) -> String { v < 10 ? String(format: "%.1f", v).replacingOccurrences(of: ".0", with: "") : String(Int(v.rounded())) }
    return n < 1000 ? "\(n)" : say(x < 999_500 ? cut(x / 1e3) + "K" : x < 999_500_000 ? cut(x / 1e6) + "M" : cut(x / 1e9) + "B", x < 1e4 ? "\(n)" : x < 99_995_000 ? cut(x / 1e4) + " 万" : cut(x / 1e8) + " 亿")
}
