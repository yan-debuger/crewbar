import Foundation

public struct Job: Equatable, Identifiable {
    public enum State: String, Codable { case working, asking, failed }
    public var id, project, step: String
    public var state: State
    public var since: Date
    /// This very question, so a later one from the same job is news again.
    public var mark: String { "\(id) \(state) \(Int(since.timeIntervalSince1970))" }
    public var away: Bool                                      // runs somewhere other than the agent's own app, such as a terminal
    public var host: Int32?                                    // the process it runs in, to find that terminal by
    public var link: String?                                   // what the Claude app calls this session
    public init(id: String, project: String, step: String, state: State = .working, since: Date, away: Bool = false) {
        (self.id, self.project, self.step, self.state, self.since, self.away) = (id, project, step, state, since, away)
    }
}

public struct Share: Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var part: Double                                    // 0...1
    public init(_ name: String, _ part: Double) { (self.name, self.part) = (name, part) }
}

/// Money or tokens that belong to no single agent: a monthly gift, a trial, points about to lapse.
public struct Credit: Equatable, Identifiable {
    public var id: String                                      // its name, with whose it is in front once several lists are one
    public var name, left: String                              // left is in its own unit, "$118" or "1,884 units"
    public var ends: Date?
    public init(_ name: String, _ left: String, ends: Date? = nil) { (self.id, self.name, self.left, self.ends) = (name, name, left, ends) }
}

public struct Agent: Equatable, Identifiable {
    public var id, name: String
    public var app: String?                                    // app name or bundle id, used only to find its icon
    public var left: Double?                                   // 0...1, nil when nobody has told us
    public var resets, read: Date?
    public var jobs: [Job] = []
    public var today: [Share] = []
    public var credits: [Credit] = []                          // soonest to lapse first
    public var limits: [Limit] = []                            // every limit its own program told us about
    public var tokens: Int?                                    // used today
    public var blind = false                                   // nobody tells us what it is doing, which is not the same as idle
    public var open: Bool?                                     // whether its app is open, nil when we can't tell
    public var hint: String?                                   // how to get at its allowance, when there is a way
    public var found = false                                   // seen on this Mac, nobody wrote a feed for it
    public init(id: String, name: String, app: String? = nil) { (self.id, self.name, self.app) = (id, name, app) }

    /// What to say about a whole crew in one breath: whoever waits for you first, then what failed, then what runs.
    public enum Mood: String, Codable { case waiting, failed, running, quiet }
    /// Whoever waits for an answer comes first. Otherwise everyone keeps their place.
    /// Whoever needs you, then whoever is busy, then the rest: the same everywhere, so the widget and the panel never disagree.
    public static func inOrder(_ all: [Agent]) -> [Agent] {
        func rank(_ a: Agent) -> Int { a.asking > 0 ? 0 : a.failed > 0 ? 1 : a.working > 0 ? 2 : 3 }
        return (0...3).flatMap { r in all.filter { rank($0) == r } }
    }
    /// The job worth naming when there is room for one.
    public var lead: Job? {
        let mood = Agent.mood([self]).0
        return jobs.first { $0.state == (mood == .waiting ? .asking : mood == .failed ? .failed : .working) }
    }
    public static func mood(_ all: [Agent]) -> (Mood, Int) {
        for (mood, n) in [(Mood.waiting, all.reduce(0) { $0 + $1.asking }), (.failed, all.reduce(0) { $0 + $1.failed }), (.running, all.reduce(0) { $0 + $1.working })] where n > 0 { return (mood, n) }
        return (.quiet, 0)
    }
    /// Nothing but credits: no allowance, no jobs, no usage today. The widget leaves it out. Claude Code always counts as an agent.
    public var loose: Bool { id != "claude" && !credits.isEmpty && left == nil && jobs.isEmpty && today.isEmpty }
    /// Closed, and nothing running. A job, or not knowing whether the app is open, keeps it with the rest.
    public var shut: Bool { !loose && jobs.isEmpty && open == false }
    /// Its maker offers no way to ask what is left, no feed says it either, and nothing is going on. There is only an app to open, so it gets no ring.
    public func isMute(at now: Date = Date()) -> Bool { !loose && share(at: now) == nil && jobs.isEmpty && !Tool.telling.contains(id) }
    /// Credits from every loose feed that have not lapsed, soonest first, those with no date last. Two feeds may both have a "Gift".
    public static func purse(_ all: [Agent], at now: Date = Date()) -> [Credit] {
        all.filter(\.loose).flatMap { a in a.credits.filter { $0.ends.map { $0 > now } ?? true }.map { var c = $0; c.id = "\(a.id)/\(c.id)"; return c } }.enumerated().sorted { ($0.element.ends ?? .distantFuture, $0.offset) < ($1.element.ends ?? .distantFuture, $1.offset) }.map(\.element)
    }
    /// The allowance has started over since the reading, or the reading is more than a day old, so the number means nothing now. A reading from after the reset is only old.
    public static func over(_ read: Date?, _ resets: Date?, _ now: Date) -> Bool { again(read, resets, now) || read.map { now.timeIntervalSince($0) > 86400 } ?? false }
    static func again(_ read: Date?, _ resets: Date?, _ now: Date) -> Bool { resets.map { r in r < now && read.map { $0 < r } ?? true } ?? false }
    public func isOver(at now: Date = Date()) -> Bool { Self.over(read, resets, now) }
    public var asking: Int { jobs.filter { $0.state == .asking }.count }
    public var failed: Int { jobs.filter { $0.state == .failed }.count }
    public var working: Int { jobs.filter { $0.state == .working }.count }
    public static let old: TimeInterval = 6 * 3600
    /// Six hours old, or from before the allowance started over.
    public static func stale(_ read: Date?, _ resets: Date?, _ now: Date) -> Bool { over(read, resets, now) || read.map { now.timeIntervalSince($0) > old } ?? false }
    public func isStale(at now: Date = Date()) -> Bool { Self.stale(read, resets, now) }
    /// Nearly out, and it is a number to go by. An old one raises no alarm.
    public func isLow(at now: Date = Date()) -> Bool { left.map { Glance.low($0) && !isStale(at: now) } ?? false }
}

/// Turns raw amounts into shares, biggest first.
public func shares(_ amounts: [String: Double]) -> [Share] {
    let total = amounts.values.reduce(0, +)
    guard total > 0 else { return [] }
    return amounts.map { Share($0.key, $0.value / total) }.sorted { ($0.part, $1.name) > ($1.part, $0.name) }
}
