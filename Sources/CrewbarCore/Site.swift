import Foundation

/// Agents that say what is left only on a page of their own website, to whoever is signed in there. Which page that is, and how to read it.
public enum Site: String, CaseIterable, Identifiable {
    case gemini, doubao, workbuddy, copilot
    public var id: String { rawValue }          // the agent's id, so the number lands on its ring
    public var name: String { switch self { case .gemini: "Gemini"; case .doubao: say("Doubao Work", "豆包工作"); case .workbuddy: "WorkBuddy"; case .copilot: "GitHub Copilot" } }
    public var page: URL {
        let u = switch self { case .gemini: "https://gemini.google.com/usage"; case .doubao: "https://www.doubao.com/member/quota-management"; case .workbuddy: "https://www.codebuddy.cn/profile/usage"; case .copilot: "https://github.com/settings/copilot/features" }
        return URL(string: u)!
    }
    /// The place where what it signed in with is kept, one for each, apart from Safari and from one another.
    public var room: UUID { let u = switch self { case .gemini: "6C1B6A52-3E0D-4A57-9F0B-0C5E2D7A1001"; case .doubao: "6C1B6A52-3E0D-4A57-9F0B-0C5E2D7A1002"; case .workbuddy: "6C1B6A52-3E0D-4A57-9F0B-0C5E2D7A1003"; case .copilot: "6C1B6A52-3E0D-4A57-9F0B-0C5E2D7A1004" }; return UUID(uuidString: u)! }

    /// On the page itself. Anywhere else, a sign-in page for one, no number is read.
    public func here(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.host == page.host else { return false }
        func tidy(_ p: String) -> String { p.hasSuffix("/") ? String(p.dropLast()) : p }
        let p = tidy(url.path), mine = tidy(page.path)
        return p == mine || self == .gemini && p.wholeMatch(of: #/\/u\/\d+\/usage/#) != nil          // somebody with several accounts
    }
    /// A page for signing in, here or at somebody else's.
    public func door(_ url: URL?) -> Bool {
        guard let url, let host = url.host else { return false }
        return host != page.host || url.path.range(of: #"(?i)/(login|signin|sign-in|session|sessions|oauth|passport)(/|$)"#, options: .regularExpression) != nil
    }

    /// The page has a button to sign in, so nobody is.
    public static func asks(_ text: String) -> Bool { text.split(whereSeparator: \.isNewline).contains { ["登录", "立即登录", "登录/注册", "登录 / 注册", "log in", "login", "sign in"].contains($0.trimmingCharacters(in: .whitespaces).lowercased()) } }

    /// Takes a number only from lines that say what it is. Nil when none does: better no ring than a wrong one.
    public static func read(_ text: String, at: Date = Date()) -> Reading? {
        let used = #/(?i)(\bused\b|\busage\b|已用|已使用|已消耗|使用了)/#, left = #/(?i)(\bleft\b|\bremaining\b|\bavailable\b|剩余|可用|还剩)/#
        // Little pictures are written as words in the page, "info" or "arrow_forward". They are no words of it.
        func picture(_ l: String) -> Bool { l.wholeMatch(of: #/[a-z]+(_[a-z]+)*/#) != nil && l.firstMatch(of: used) == nil && l.firstMatch(of: left) == nil }
        var lines: [String] = []
        for raw in text.split(whereSeparator: \.isNewline).prefix(4000) { let l = String(raw.prefix(300)).trimmingCharacters(in: .whitespaces); if !l.isEmpty, !picture(l) { lines.append(l) } }
        func way(_ s: String) -> Bool? { let u = s.firstMatch(of: used) != nil, l = s.firstMatch(of: left) != nil; return u == l ? nil : u }          // both, or neither: it could be either
        var out: [Limit] = [], spots: [(from: Int, at: Int)] = []
        for (i, l) in lines.enumerated() {
            var part: Double?
            if let m = l.firstMatch(of: #/(?:^|[^\d.,])(\d{1,3}(?:\.\d+)?)\s*[%％]/#), l.matches(of: #/[%％]/#).count == 1, let n = Double(m.1), n <= 100 { part = n / 100 }
            else if let m = l.firstMatch(of: #/(?:^|[^\d.,\/])(\d[\d,]*(?:\.\d+)?)\s*\/\s*(\d[\d,]*(?:\.\d+)?)(?![\d\/])/#), l.matches(of: #/\//#).count == 1,
                    let a = Double(m.1.replacing(",", with: "")), let b = Double(m.2.replacing(",", with: "")), b > 0, a <= b { part = a / b }
            guard let part else { continue }
            let before = i > 0 && lines[i - 1].count < 40 ? lines[i - 1] : "", after = i + 1 < lines.count && lines[i + 1].count < 40 ? lines[i + 1] : ""
            guard let spent = way(l) ?? way(before) ?? (after.firstMatch(of: #/\d/#) == nil ? way(after) : nil) else { continue }
            let j = (0...2).lazy.map { i - $0 }.first { n in n >= 0 && title(lines[n]) != nil && n > (spots.last?.at ?? -1) }
            out.append(Limit(j.flatMap { title(lines[$0]) } ?? say("In total", "全部额度"), spent ? 1 - part : part, resets: nil)); spots.append((j ?? i, i))
        }
        for k in out.indices {          // it says when it starts over somewhere between its own name and the next
            let end = min(k + 1 < spots.count ? max(spots[k + 1].from, spots[k].at + 1) : lines.count, spots[k].at + 3)
            out[k].resets = (spots[k].from..<end).lazy.compactMap { resets(lines[$0], at: at) }.first
        }
        guard !out.isEmpty, out.count <= 12 else { return nil }          // a dozen and more is a table of something else
        return Reading(out, at: at)
    }
    /// What the number is about: the words before it, when they say more than that it was used.
    private static func title(_ s: String) -> String? {
        if s.firstMatch(of: #/\d/#) == nil, s.count >= 4 || !s.allSatisfy(\.isASCII), s.count <= 24, s.count >= 2, s.wholeMatch(of: #/(?i)used|usage|left|remaining|available|已用|已使用|已消耗|使用了|剩余|可用|还剩/#) == nil, s.firstMatch(of: #/(?i)reset|重置|刷新|updated|更新/#) == nil { return s }
        let bare = s.replacing(#/[\d,.]+\s*(\/\s*[\d,.]+|[%％])/#, with: "").replacing(#/(?i)\b(used|usage|left|remaining|available|of|your)\b|已用|已使用|已消耗|使用了|剩余|可用|还剩|[:：·•|]/#, with: " ").split(separator: " ").joined(separator: " ")
        return bare.count >= 2 && bare.count <= 24 && bare.firstMatch(of: #/\d{3,}/#) == nil && bare.firstMatch(of: #/(?i)reset|重置|刷新/#) == nil ? bare : nil
    }

    /// "Resets at 10:38 AM", "Resets Jan 3 at 10:38 PM", "1月3日 22:38 重置": the next time the clock says so, here, as the page shows it in your own time.
    static func resets(_ s: String, at now: Date) -> Date? {
        guard s.firstMatch(of: #/(?i)\breset|重置|刷新/#) != nil, let t = s.firstMatch(of: #/(?i)(上午|下午|晚上|凌晨|中午)?\s*(\d{1,2})[:：](\d{2})\s*([ap]\.?m\b)?/#), var h = Int(t.2), let m = Int(t.3), h < 24, m < 60 else { return nil }
        let half = (t.1.map(String.init) ?? "") + (t.4.map { $0.lowercased() } ?? "")
        if !half.isEmpty { guard h <= 12 else { return nil }; let late = half.hasPrefix("p") || ["下午", "晚上", "中午"].contains(half); if half != "中午" || h != 11 { h = h % 12 + (late ? 12 : 0) } }
        let cal = Calendar.current; var day: (month: Int, day: Int)?
        if let d = s.firstMatch(of: #/(?i)\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})\b/#), let n = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"].firstIndex(of: d.1.lowercased()), let x = Int(d.2) { day = (n + 1, x) }
        else if let d = s.firstMatch(of: #/(\d{1,2})\s*月\s*(\d{1,2})\s*日/#), let n = Int(d.1), let x = Int(d.2) { day = (n, x) }
        var c = DateComponents(hour: h, minute: m, second: 0); c.month = day?.month; c.day = day?.day
        guard let next = cal.nextDate(after: now, matching: c, matchingPolicy: .nextTime), next.timeIntervalSince(now) < 32 * 86400 else { return nil }
        return next
    }

    /// Calls Gemini's two limits what the others call theirs. The first is counted over five hours, the other over a week.
    func tidy(_ r: Reading) -> Reading {
        guard self == .gemini, r.limits.count == 2 else { return r }
        var r = r
        for i in 0..<2 { let week = r.limits[i].name.firstMatch(of: #/(?i)week|周/#) != nil; guard week == (i == 1) else { return r } }
        (r.limits[0].name, r.limits[0].lasts, r.limits[1].name, r.limits[1].lasts) = (Reading.span(300), 5 * 3600, Reading.span(10080), 7 * 86400); return r
    }
    /// What this page says. Doubao's has bars that are spent one after the other.
    public func read(_ text: String, at: Date = Date()) -> Reading? {
        (self == .doubao ? Reading.page(text.split(whereSeparator: \.isNewline).map(String.init), at: at) : nil) ?? Self.read(text, at: at).map(tidy)
    }

    /// Puts what the pages said on their rings. What is known from somewhere else, and later, stays.
    public static func fill(_ agents: [Agent], with said: [Site: Reading]) -> [Agent] {
        var all = agents
        for (site, r) in said.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            if !all.contains(where: { $0.id == site.id }) { var a = Agent(id: site.id, name: site.name, app: Known.apps.first { $0.id == site.id }?.bundle); a.blind = true; all.insert(a, at: all.firstIndex(where: \.loose) ?? all.count) }
            let i = all.firstIndex { $0.id == site.id }!
            guard (all[i].read ?? .distantPast) <= r.at, let l = Agent.tightest(r.limits) else { continue }
            all[i].limits = r.limits; all[i].left = l.left; all[i].resets = l.resets; all[i].read = r.at; all[i].found = false
        }
        return all
    }
}
