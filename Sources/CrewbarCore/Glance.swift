import Foundation

/// The two lines at the bottom of the panel. The name may be cut short, what follows it never is.
public struct Words: Equatable {
    public var name: String, value = "", joint = " · "                    // a sentence is joined by a space
    public var details: [String] = [""]                                    // the second line, the longest way of saying it first
    public var parts: [String] = []                                        // the same in pieces, for VoiceOver
    public var dot: Job.State?                                             // somebody needs you: the dot from their ring
    public var title: String { value.isEmpty ? name : name + joint + value }
    public var detail: String { details.first ?? "" }
}

/// What the small panel says: one idle sentence, and what a cell says when you rest on it.
public enum Glance {
    /// Below a fifth it is time to say so. Goes by the number people see, so nothing reads 20% in red.
    public static func low(_ part: Double) -> Bool { (part * 100).rounded() < 20 }

    /// Ends within three days. No date is never soon, and neither is one that has passed.
    public static func soon(_ credit: Credit, at now: Date = Date()) -> Bool {
        credit.ends.map { $0 > now && $0.timeIntervalSince(now) < 3 * 86400 } == true
    }

    /// Ways to write the day a credit ends, longest first. Within the week it is the weekday, further off the date, so the cells read alike.
    /// As the first of several, it says so if there is room.
    public static func days(_ credit: Credit, at now: Date = Date(), first: Bool = false) -> [String] {
        guard let e = credit.ends else { return [""] }
        let c = Calendar.current, away = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: e)).day ?? 9
        let short = 1..<7 ~= away ? e.formatted(.dateTime.weekday(.abbreviated).locale(tongue)) : ""
        let long = day(e, at: now)                                             // on its own it starts with a capital, like the weekdays
        let plain = long == e.formatted(.dateTime.month(.abbreviated).day().locale(tongue))          // neither today nor with a year
        let dates = !plain ? [long] : (chinese ? [] : [long]) + [e.formatted(.dateTime.month(.defaultDigits).day().locale(tongue))]          // in Chinese the long form hardly ever fits, and one alone would stand out
        let ways = away == 1 ? [long, short] : short.isEmpty ? dates : [short]
        return (first ? ways.map { say("Due \($0)", "最早\($0)") } : []) + ways.map { $0.prefix(1).uppercased() + $0.dropFirst() } + [""]
    }

    /// When nothing is pointed at. One thing only, the most pressing.
    public static func idle(_ agents: [Agent], now: Date = Date()) -> Words {
        let crew = agents.filter { !$0.loose }, purse = Agent.purse(agents, at: now)
        func tell(_ name: String, _ value: String, _ details: [String?], dot: Job.State? = nil) -> Words {
            let ways = details.compactMap { $0 }
            return Words(name: name, value: value, joint: " ", details: ways.isEmpty ? [""] : ways, dot: dot)
        }
        if let a = Agent.inOrder(crew).first(where: { $0.asking > 0 }) {
            return tell(a.name, a.asking > 1 ? say("has \(a.asking) waiting for you", "有 \(a.asking) 项在等你回复") : say("is waiting for you", "在等你回复"), [a.lead?.project], dot: .asking)
        }
        if let a = Agent.inOrder(crew).first(where: { $0.failed > 0 }) {
            return Words(name: a.name, value: say(a.failed > 1 ? "\(a.failed) tasks failed" : "Task failed", "有 \(a.failed) 项失败"), joint: say(" · ", " "), details: [a.lead?.project ?? ""], dot: .failed)
        }
        if let c = purse.first(where: { soon($0, at: now) }), let e = c.ends {
            return tell(c.name, say("expires \(day(e, at: now))", "\(day(e, at: now))到期"), [say("\(c.left) left", "剩余 \(c.left)")])
        }
        let fresh = crew.filter { $0.left != nil && !$0.isStale(at: now) }.sorted { $0.left! < $1.left! }
        if let a = fresh.first, a.isLow(at: now) {
            return tell(a.name, say("has \(percent(a.left!)) left", "只剩 \(percent(a.left!))"), a.fate(a.tightest, resets: a.resets, at: now))
        }
        let busy = crew.filter { $0.working > 0 }, run = busy.reduce(0) { $0 + $1.working }
        if run > 0 { return tell(say("\(run) running", "\(run) 项正在运行"), "", [busy.map(\.name).joined(separator: say(", ", "、"))]) }
        if let a = fresh.first {
            let n = percent(a.left!)
            return tell(say("Plenty left", "额度充足"), "", fresh.count > 1 ? [say("Least: \(a.name), \(n)", "最少的是 \(a.name)，剩余 \(n)"), say("Least: \(n)", "最少的剩余 \(n)")] : [])
        }
        if !crew.isEmpty { return Words(name: say("No recent allowance", "暂无最新额度")) }          // nobody has a number to go by, so promise nothing
        guard let c = purse.first else { return Words(name: say("Nothing to show yet", "暂无内容")) }
        return tell(say("No credits expire soon", "近期没有额度到期"), "", c.ends.map { e in [say("Next: \(c.name), \(day(e, at: now))", "最早到期的是 \(c.name)，\(day(e, at: now))"), say("Next: \(day(e, at: now))", "最早 \(day(e, at: now))到期")] } ?? [])
    }

    /// Resting on an agent: name and what is left, then the rest, what needs you first.
    public static func of(_ agent: Agent, queued: Int = 0, now: Date = Date()) -> Words {
        let left = agent.share(at: now)
        var bits: [String] = [], brief: [String] = []
        func add(_ s: String, or short: String? = nil) { bits.append(s); brief.append(short ?? s) }
        if agent.asking > 0 { add(agent.asking > 1 ? say("\(agent.asking) waiting", "\(agent.asking) 项等待回复") : say("Waiting for you", "等待回复")) }
        if agent.failed > 0 { add(agent.failed > 1 ? say("\(agent.failed) failed", "\(agent.failed) 项失败") : say("Failed", "失败")) }
        if agent.working > 0 {
            let plain = say("\(agent.working) running", "\(agent.working) 项正在运行"), step = agent.working == 1 ? agent.jobs.first { $0.state == .working }?.step ?? "" : ""
            add(step.isEmpty ? plain : step, or: plain)
        }
        if queued > 0 { add(say("\(queued) queued", "\(queued) 项排队中")) }
        if Agent.again(agent.read, agent.resets, now), agent.left != nil { add(say("Allowance reset, waiting for an update", "额度已重置，等待更新")) }
        else if left == nil, !Tool.telling.contains(agent.id) { add(agent.hint ?? say("Doesn’t share its allowance", "未提供额度查询")) }
        else if left == nil, agent.left != nil, let r = agent.read { let ago = back(r, now); add(say("Last updated \(ago)", "额度上次更新于 \(ago)"), or: say("Outdated", "待更新")) }
        else if left == nil { add(say("No allowance to read", "暂时读不到额度")) }
        else if agent.isStale(at: now), let r = agent.read { add(say("Updated \(back(r, now))", "\(back(r, now))更新")) }
        else if case let ways = agent.fate(agent.tightest, resets: agent.resets, at: now), let long = ways.first { add(long, or: ways.last) }
        // An agent at work in a terminal is there, whether or not its app is open.
        if agent.open == false, agent.asking + agent.working + queued == 0 { add(say("Not open", "未打开")) }
        else if agent.blind, agent.open == true { add(say("Open", "已打开")) }
        // Never the same line twice: choosing among two views with one name is a crash.
        let ways = ([bits] + (1...max(1, brief.count)).reversed().map { Array(brief.prefix($0)) }).reduce(into: [[String]]()) { if !$0.contains($1) { $0.append($1) } }
        return Words(name: agent.name, value: agent.allowance(at: now) ?? "", details: ways.map { $0.joined(separator: " · ") }, parts: bits)
    }

    public static func of(_ credit: Credit, now: Date = Date()) -> Words {
        let end = credit.ends.map { $0 <= now ? say("Expired", "已到期") : say("Expires \(day($0, at: now))", "\(day($0, at: now))到期") } ?? say("Doesn’t expire", "没有到期日")
        return Words(name: credit.name, value: credit.left, details: [end])
    }

    /// VoiceOver: whole sentences, without the signs that are only there for the eye.
    public static func spoken(_ agent: Agent, queued: Int = 0, now: Date = Date()) -> String { spoken(of(agent, queued: queued, now: now)) }
    public static func spoken(_ credit: Credit, now: Date = Date()) -> String { spoken(of(credit, now: now)) }
    public static func aloud(_ s: String) -> String { s.replacingOccurrences(of: "~", with: say("about ", "约 ")) }
    public static func spoken(_ w: Words) -> String {
        let value = aloud(w.value), first = w.joint == " " ? [w.title] : [w.name, value]
        return (first + (w.parts.isEmpty ? [w.detail] : w.parts)).filter { !$0.isEmpty }.joined(separator: say(", ", "，"))
    }
}

/// Chinese has a space beside a figure and none between words. 一 counts as a number too, so go by the script.
private func gap(_ c: Character?) -> String { c?.isASCII == true ? " " : "" }

public func percent(_ part: Double) -> String { "\(Int((part * 100).rounded()))%" }

extension Agent {
    /// What is left, as it is written. Hours old it is about right at best, from before a reset it is nothing to go by.
    public func share(at now: Date = Date()) -> String? { isOver(at: now) ? nil : left.map { (isStale(at: now) ? "~" : "") + percent($0) } }
    /// The same for one limit of several, which may have started over before the others.
    public func share(of l: Limit, at now: Date = Date()) -> (text: String, low: Bool) {
        if Self.over(read, l.resets, now) { return ("–", false) }
        let old = Self.stale(read, l.resets, now)                             // each by its own reset, not by the tightest one's
        return ((old ? "~" : "") + percent(l.left), !old && Glance.low(l.left))
    }
    /// "Out around 3:40 PM", for a limit that will not last until it resets. To five minutes, it is only a guess, and more than a day ahead not even the hour is.
    func runsOut(_ l: Limit, at now: Date = Date()) -> String? {
        l.gone(read: read, at: now).flatMap { end in
            let t = Date(timeIntervalSinceReferenceDate: (end.timeIntervalSinceReferenceDate / 300).rounded() * 300)
            guard t.timeIntervalSince(now) >= 300, l.resets.map({ t < $0 }) ?? true else { return nil }
            let c = Calendar.current, days = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: t)).day ?? 9
            let clock = Date.FormatStyle.dateTime.hour().minute().locale(tongue)
            let at = days > 5 ? CrewbarCore.day(t, at: now) : t.formatted(Calendar.current.isDate(t, inSameDayAs: now) ? clock : t.timeIntervalSince(now) < 86400 ? clock.weekday(.abbreviated) : .dateTime.weekday(.abbreviated).locale(tongue))
            return say("Out around \(at)", "约\(gap(at.first))\(at)\(gap(at.last))用完")
        }
    }
    /// What becomes of an allowance, the longest way of saying it first: when it runs out, should it come to that, and when it starts over.
    public func fate(_ l: Limit?, resets: Date?, at now: Date = Date()) -> [String] {
        guard let r = resets, r > now else { return [] }
        let again = when(r, at: now)
        guard let end = l.flatMap({ runsOut($0, at: now) }) else { return [say("Resets \(again)", "\(again)\(gap(again.last))重置")] }
        return [say("\(end), resets \(again)", "\(end)，\(again)\(gap(again.last))重置"), end]
    }
    /// Under the ring: the number, or what else is known. A dash looks like something broke.
    public func caption(at now: Date = Date()) -> String { share(at: now) ?? open.map { $0 ? say("Open", "已打开") : say("Not open", "未打开") } ?? "–" }
    public func allowance(at now: Date = Date()) -> String? { share(at: now).map { say("\($0) left", "剩余 \($0)") } }
}

/// Dates in the language of the words around them, with the clock the Mac is set to.
let tongue: Locale = {
    var c = Locale.Components(locale: .current)
    c.languageComponents = Locale.Language.Components(identifier: say("en", "zh-Hans")); c.hourCycle = Locale.current.hourCycle
    return Locale(components: c)
}()

/// The day a credit lapses, short enough for a cell. The year only when it is another one and far off.
public func day(_ t: Date, at now: Date = Date()) -> String {
    let c = Calendar.current, away = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: t)).day ?? 9
    if away == 0 { return say("today", "今天") }; if away == 1 { return say("tomorrow", "明天") }
    if c.component(.year, from: t) != c.component(.year, from: now), t.timeIntervalSince(now) > 180 * 86400 { return t.formatted(.dateTime.year().month(.abbreviated).day().locale(tongue)) }
    return t.formatted(.dateTime.month(.abbreviated).day().locale(tongue))
}

public func when(_ t: Date, at now: Date = Date()) -> String {
    let clock = Date.FormatStyle.dateTime.hour().minute().locale(tongue)
    if Calendar.current.isDate(t, inSameDayAs: now) { return t.formatted(clock) }
    if t == Calendar.current.startOfDay(for: t), t.timeIntervalSince(now) < 6 * 86400 { return t.formatted(.dateTime.weekday(.abbreviated).locale(tongue)) }          // midnight sharp: all we were told is the day
    return t.formatted(t.timeIntervalSince(now) < 6 * 86400 ? clock.weekday(.abbreviated) : .dateTime.month(.abbreviated).day().locale(tongue))
}

/// How long ago a reading was taken. Hours are enough here.
public func back(_ t: Date, _ now: Date) -> String {
    let gone = now.timeIntervalSince(t)
    if gone < 60 { return say("just now", "刚刚") }
    if gone >= 86400 {
        let c = Calendar.current, d = c.dateComponents([.day], from: c.startOfDay(for: t), to: c.startOfDay(for: now)).day ?? 1
        return d < 2 ? say("yesterday", "昨天") : say("\(d) days ago", "\(d) 天前")
    }
    let h = Int(gone) / 3600, span = h > 0 ? say("\(h)h", "\(h) 小时") : ago(t, now)
    return say("\(span) ago", "\(span)前")
}

/// How long something has been going on.
public func ago(_ t: Date, _ now: Date) -> String {
    let s = max(0, Int(now.timeIntervalSince(t)))
    if s < 60 { return say("\(s)s", "\(s) 秒") }
    if s < 3600 { return say("\(s / 60)m", "\(s / 60) 分钟") }
    if s < 86400 { return say("\(s / 3600)h \(s % 3600 / 60)m", "\(s / 3600) 小时 \(s % 3600 / 60) 分") }
    return say("\(s / 86400)d", "\(s / 86400) 天")
}

/// Arrow keys over rows of cells. Left and right stay in the row, up and down keep the column, and a shorter row gives its last cell.
public enum Rows {
    public static func cut<T>(_ all: [T], by n: Int) -> [[T]] { stride(from: 0, to: all.count, by: n).map { Array(all[$0..<min($0 + n, all.count)]) } }
    /// How many rings to a row. Five still fit side by side, so a fifth never gets a row to itself; what needs more rows is shared out between them.
    public static func fair(_ n: Int, most: Int = 5) -> Int {
        guard n > 1, most > 0 else { return 1 }
        for rows in ((n + most - 1) / most)...n { let per = (n + rows - 1) / rows; if n <= per || n % per != 1 { return per } }          // as few rows as will do, and none left with one
        return 1
    }
    /// Where a menu's top goes: right under its button, or right over it when the screen ends before the menu does. Counted upwards, as the screen is.
    public static func hang(under: CGFloat, over: CGFloat, height: CGFloat, floor: CGFloat, ceiling: CGFloat) -> CGFloat {
        if under - height >= floor { return under }
        return over + height <= ceiling ? over + height : min(ceiling, max(under, floor + height))
    }
    /// Nothing where there is no way on.
    public static func step<T: Equatable>(from cell: T, in rows: [[T]], dx: Int = 0, dy: Int = 0, column: Int? = nil) -> T? {
        guard let row = rows.firstIndex(where: { $0.contains(cell) }), let col = rows[row].firstIndex(of: cell) else { return nil }
        if dx != 0 { return rows[row].indices.contains(col + dx) ? rows[row][col + dx] : nil }
        guard dy != 0, rows.indices.contains(row + dy), !rows[row + dy].isEmpty else { return nil }
        return rows[row + dy][min(column ?? col, rows[row + dy].count - 1)]
    }
}
