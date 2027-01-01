import Darwin
import Foundation

/// How short the Mac is of memory, in its own words.
public enum Strain: Int, Comparable, Sendable {
    case none = 1, some = 2, severe = 4
    public static func < (a: Strain, b: Strain) -> Bool { a.rawValue < b.rawValue }
    public static var now: Strain {
        var level: Int32 = 0, size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .none }          // can't tell: hold nobody up
        return Strain(rawValue: Int(level)) ?? .none
    }
}

/// What runs under the agents right now, read from the system without asking it to start anything.
public struct Load {
    public struct Process: Equatable {
        public var pid, parent: Int32, born: Date, memory: UInt64, work: TimeInterval          // work: processor time so far
        public init(pid: Int32, parent: Int32, born: Date, memory: UInt64 = 0, work: TimeInterval = 0) { (self.pid, self.parent, self.born, self.memory, self.work) = (pid, parent, born, memory, work) }
    }
    /// A command and everything it started.
    public struct Tree: Equatable { public var root, agent: Int32, born: Date, memory: UInt64, each: [Int32: TimeInterval]; public var work: TimeInterval { each.values.reduce(0, +) } }
    public var trees: [Tree] = [], at: Date
    public init(at: Date = Date()) { self.at = at }

    /// `aside`: the helpers that wait in line. A tree with one of those in it is no work.
    public init(_ all: [Process], under agents: Set<Int32>, aside: Set<Int32> = [], at: Date = Date()) {
        self.at = at
        let kids = Dictionary(grouping: all, by: \.parent)
        for a in agents { for k in kids[a] ?? [] where !agents.contains(k.pid) {
            var t = Tree(root: k.pid, agent: a, born: k.born, memory: 0, each: [:]), todo = [k], seen: Set<Int32> = [a], waits = false
            while let p = todo.popLast() { guard seen.insert(p.pid).inserted else { continue }; if aside.contains(p.pid) { waits = true }; t.memory += p.memory; t.each[p.pid] = p.work; todo += (kids[p.pid] ?? []).filter { !agents.contains($0.pid) } }
            if !waits { trees.append(t) }
        } }
    }

    public static func read(under agents: Set<Int32>, aside: Set<Int32> = []) -> Load {
        var ids = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&ids, Int32(ids.count * MemoryLayout<Int32>.size)))
        var all = ids.prefix(max(0, n)).compactMap { pid -> Process? in
            var i = proc_bsdinfo(); guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return nil }
            return Process(pid: pid, parent: Int32(i.pbi_ppid), born: Date(timeIntervalSince1970: Double(i.pbi_start_tvsec) + Double(i.pbi_start_tvusec) / 1e6))
        }
        // Only those under an agent are weighed.
        let kids = Dictionary(grouping: all.indices, by: { all[$0].parent }); var todo = agents.flatMap { kids[$0] ?? [] }, seen: Set<Int> = []
        var base = mach_timebase_info(); mach_timebase_info(&base); let tick = Double(base.numer) / Double(base.denom) / 1e9
        while let i = todo.popLast() {
            guard seen.insert(i).inserted else { continue }; todo += kids[all[i].pid] ?? []
            var u = rusage_info_v4(); let ok = withUnsafeMutablePointer(to: &u) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(all[i].pid, RUSAGE_INFO_V4, $0) } }
            if ok == 0 { all[i].memory = u.ri_phys_footprint; all[i].work = Double(u.ri_user_time + u.ri_system_time) * tick }
        }
        return Load(all, under: agents, aside: aside)
    }

    static let big: UInt64 = 600 << 20, settling: TimeInterval = 15, starting: TimeInterval = 3, slow: TimeInterval = 10          // slow: things start late on a Mac short of memory
    /// How many places are taken: whatever is big and busy, and whatever was let in and has not had time to show what it is.
    public func taken(since before: Load?, letIn: [(agent: Int32, at: Date)], _ strain: Strain = .none) -> Int {
        let old = Dictionary((before?.trees ?? []).map { ($0.root, $0.each) }, uniquingKeysWith: { a, _ in a }), gap = before.map { at.timeIntervalSince($0.at) } ?? 0
        // Process by process: one that ends takes its time with it, and the sum would seem to run backwards.
        func did(_ t: Tree, since was: [Int32: TimeInterval]) -> TimeInterval { t.each.reduce(0) { $0 + max(0, $1.value - (was[$1.key] ?? 0)) } }
        var busy = Set(trees.filter { t in t.memory >= Self.big && (old[t.root].map { gap <= 0 || did(t, since: $0) / gap > 0.05 || Set($0.keys) != Set(t.each.keys) } ?? true) }.map(\.root)), coming = 0
        // Each one let in goes with the first process of that agent born after it, so a late one is not taken for the next.
        let wait = strain == .none ? Self.starting : Self.slow; var spoken: Set<Int32> = []
        let born = trees.sorted { $0.born < $1.born }
        for one in letIn.sorted(by: { $0.at < $1.at }) {
            if let t = born.first(where: { $0.agent == one.agent && $0.born >= one.at - 0.5 && !spoken.contains($0.root) }) { spoken.insert(t.root); if at.timeIntervalSince(t.born) < Self.settling { busy.insert(t.root) } }
            else if at.timeIntervalSince(one.at) < wait { coming += 1 }
        }
        return busy.count + coming
    }
}

/// Commands waiting for their turn, first come first served. It only ever says "not yet": what may run is decided elsewhere.
public struct Queue {
    public struct Place: Identifiable, Equatable {
        public let id: UUID, agent, session, folder, what: String, since: Date
        public init(id: UUID = UUID(), agent: String, session: String, folder: String = "", what: String, since: Date = Date()) { (self.id, self.agent, self.session, self.folder, self.what, self.since) = (id, agent, session, folder, what, since) }
    }
    /// A hook is given up on after 600 seconds. Before that everyone goes, still one after the other.
    public static let patience: TimeInterval = 480, pause: TimeInterval = 5
    public private(set) var places: [Place] = []
    private var last = Date.distantPast
    public init() {}
    public mutating func join(_ p: Place) { places.append(p) }
    @discardableResult public mutating func leave(_ id: UUID) -> Bool { let n = places.count; places.removeAll { $0.id == id }; return places.count < n }

    /// One for every 12 GB, up to four. Short of memory: one at a time. Very short: nothing new.
    public static func room(_ strain: Strain, memory: UInt64) -> Int { strain == .severe ? 0 : strain == .some ? 1 : max(1, min(4, Int((Double(memory) / Double(12 << 30)).rounded(.down)))) }

    public mutating func next(taken: Int, room: Int, at now: Date = Date()) -> Place? {
        guard let first = places.first else { return nil }
        guard taken < room || now.timeIntervalSince(first.since) >= Self.patience && now.timeIntervalSince(last) >= Self.pause else { return nil }
        last = now; return places.removeFirst()
    }
}

/// The question a PreToolUse hook brings: a shell command about to run.
public struct Start {
    public let session, folder, command: String
    public var what: String { Ask.clean(command.replacingOccurrences(of: "\n", with: " ")) }          // on one line, to be read
    public init?(_ data: Data) {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], d["hook_event_name"] as? String == "PreToolUse", d["tool_name"] as? String == "Bash",
              let c = (d["tool_input"] as? [String: Any])?["command"] as? String else { return nil }
        session = d["session_id"] as? String ?? ""; folder = Ask.clean(((d["cwd"] as? String ?? "") as NSString).lastPathComponent); command = c
    }
    /// Over in a moment, whatever it is pointed at. Everything else takes a place, since a list of heavy ones is never complete.
    public static func light(_ command: String) -> Bool {
        guard command.utf8.count <= 8192, let parts = Familiar.split(command), !parts.isEmpty else { return false }
        let quick: Set<String> = ["ls", "cat", "head", "tail", "wc", "grep", "rg", "cut", "echo", "pwd", "mkdir", "touch", "which", "stat", "df", "true", "cd", "date", "sleep"]
        return parts.allSatisfy { w in quick.contains(w[0]) && !(w[0] == "rg" && w.contains { a in ["--pre", "--hostname", "--search-zip"].contains { a.hasPrefix($0) } || a.hasPrefix("-") && !a.hasPrefix("--") && a.contains("z") }) || w[0] == "git" && w.count > 1 && ["status", "diff", "log", "show", "branch", "rev-parse", "ls-files", "add", "remote"].contains(w[1]) }
    }
}
