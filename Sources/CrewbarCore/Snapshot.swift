import Foundation

/// What the widget needs, written by the app. The widget lives in a sandbox and may read this one folder only.
public struct Snapshot: Codable, Equatable {
    public struct Line: Codable, Equatable {
        public var project, step: String, state: Job.State, since: Date
        public init(project: String, step: String, state: Job.State = .working, since: Date) { (self.project, self.step, self.state, self.since) = (project, step, state, since) }
    }
    public struct One: Codable, Equatable, Identifiable {
        public var id, name: String, left: Double?, read: Date?, resets: Date?
        public var jobs: [Line], blind: Bool                    // the most pressing job first
        public var open: Bool?                                  // its app, for one that says nothing about its work
        public var off: Bool?                                   // Crewbar itself is not running, set when it is read
        public init(id: String, name: String, left: Double?, read: Date?, resets: Date? = nil, jobs: [Line] = [], blind: Bool = false) {
            (self.id, self.name, self.left, self.read, self.resets, self.jobs, self.blind) = (id, name, left, read, resets, jobs, blind)
        }
        /// Worked out when it is drawn, so a reading still grows old after the app has quit.
        public func isStale(at now: Date) -> Bool { Agent.stale(read, resets, now) }
        /// What it is doing, in one line. The panel and the widget say it in the same words.
        public var line: String {
            guard let j = jobs.first else { return off == true ? say("Crewbar isn’t open", "Crewbar 未打开") : blind ? (open.map { $0 ? say("App open", "已打开") : say("Not open", "未打开") } ?? say("No status", "状态不可用")) : say("Idle", "空闲") }
            return [Step.short(j.project), j.step].filter { !$0.isEmpty }.joined(separator: say(": ", "，")) + (jobs.count > 1 ? say(" +\(jobs.count - 1)", "，另有 \(jobs.count - 1) 项") : "")
        }
        /// For the widget, which is redrawn on news only: a running step would be old by the time you look, so it just says busy.
        public var glance: String {
            guard mood == .working else { return line }
            var a = self; a.jobs = a.jobs.map { Line(project: $0.project, step: say("Busy", "正在运行"), since: $0.since) }; return a.line
        }
        public func level(at now: Date) -> String { left.map { isStale(at: now) ? say("Outdated", "待更新") : percent($0) } ?? "" }
        /// For VoiceOver, the same in the panel and the widget.
        public func spoken(at now: Date, glance short: Bool = false) -> String {
            [name, mood == .failed ? say("failed", "失败") : mood == .asking && !jobs[0].step.hasPrefix(say("Waiting for you", "等待")) ? say("waiting for you", "等待回复") : nil, short ? glance : line, left == nil ? nil : isStale(at: now) ? say("allowance out of date", "额度待更新") : say("\(level(at: now)) left", "剩 \(level(at: now))")].compactMap { $0 }.joined(separator: say(", ", "，"))
        }
        public var mood: Job.State? { jobs.first?.state }
    }
    public var crew: [One], at: Date?                           // when the app last vouched for this, nil once it has quit
    public static let trust: TimeInterval = 1500                // how long its word holds
    /// Without the app nobody knows what is running, so old jobs are dropped instead of repeated.
    public func crew(at now: Date) -> [One] {
        if let at, now.timeIntervalSince(at) < Self.trust { return crew }
        return crew.map { var a = $0; (a.jobs, a.blind, a.off, a.open) = ([], true, true, nil); return a }
    }
    public init(_ agents: [Agent], at: Date? = Date()) {
        self.at = at
        crew = Agent.inOrder(agents).map { a in
            let jobs = [Job.State.asking, .failed, .working].flatMap { s in a.jobs.filter { $0.state == s } }
            var one = One(id: a.id, name: a.name, left: a.left.map { ($0 * 100).rounded() / 100 }, read: a.read, resets: a.resets, jobs: jobs.map { Line(project: $0.project, step: $0.step, state: $0.state, since: $0.since) }, blind: a.blind)
            one.open = a.blind ? a.open : nil; return one
        }
    }
    /// Everything the widget shows: decides whether it is worth waking.
    public var gist: [String] { crew.map { "\($0.id) \($0.open.map(String.init) ?? "") \($0.isStale(at: Date()) ? -2 : $0.left.map { Int(($0 * 100).rounded()) } ?? -1) " + $0.jobs.map { "\($0.project) \($0.state) \($0.state == .working ? "" : $0.step)" }.joined(separator: ", ") } }

    public static func folder(home: URL) -> URL { home.appendingPathComponent("Library/Application Support/Crewbar/widget") }
    public static func read(_ folder: URL) -> Snapshot? { (try? Data(contentsOf: folder.appendingPathComponent("crew.json"))).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) } }
    public func write(_ folder: URL) throws { try JSONEncoder().encode(self).write(to: folder.appendingPathComponent("crew.json"), options: .atomic) }
}
