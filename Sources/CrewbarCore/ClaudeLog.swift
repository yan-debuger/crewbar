import Darwin
import Foundation

/// Follows the session files Claude Code already writes to disk. Takes the time, project, tool name, file name and
/// token counts; conversation text is never kept. Everything stays in memory.
public final class ClaudeLog {
    struct Session { var project = "", step = "", state = "", away = false; var since: Date, seen: Date; var tools: Set<String> = [], asks: Set<String> = []; var helpers: [String: (at: Date, over: Bool)] = [:] }

    let root: URL
    private var offset: [String: (at: UInt64, file: UInt64)] = [:]
    private(set) var sessions: [String: Session] = [:]
    private var spent: [String: (project: String, cost: Double, tokens: Int)] = [:]
    private var met: Set<String> = []                                      // sessions that have been in the live list
    private var live: [String: Live]?                                      // nil: this Claude Code does not say
    private var waits: [String: Date] = [:]                                // when each question was first seen
    private var day: Date, newDay = false
    private let clock: () -> Date

    public init(root: URL, clock: @escaping () -> Date = Date.init) {
        self.root = Self.real(root); self.clock = clock; day = Calendar.current.startOfDay(for: clock())
    }

    private static let questions = ["AskUserQuestion", "ExitPlanMode"]
    private static let longestLine = 64 << 20, longestWait: TimeInterval = 12 * 3600

    /// Reads everything written today, plus the end of files a session may still be waiting in. Later calls only touch what is new, so it is safe to call again after missed events.
    public func start() {
        guard let all = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for case let url as URL in all where url.pathExtension == "jsonl" {
            let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if changed >= min(day, clock() - Self.longestWait) || live?[url.deletingPathExtension().lastPathComponent] != nil { read(url.path) }
        }
    }

    public func read(_ path: String) {
        guard path.hasSuffix(".jsonl"), (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeRegular, let file = FileHandle(forReadingAtPath: path) else { return }
        defer { try? file.close() }
        roll()
        let (end, id) = size(path)
        let known = offset[path], same = known.map { $0.file == id && $0.at <= end && endsLine(file, $0.at) } ?? false
        if known != nil, !same, !path.contains("/subagents/") { sessions[(path as NSString).lastPathComponent.replacingOccurrences(of: ".jsonl", with: "")] = nil }   // written anew: forget what the old one said
        var at = same ? known!.at : firstLineThatMatters(file, end)
        try? file.seek(toOffset: at)
        var rest = Data()
        var more = true
        while more {
            autoreleasepool {
                guard let block = try? file.read(upToCount: 1 << 20), !block.isEmpty else { more = false; return }
                rest.append(block)
                let ends = Self.ends(rest)
                guard let last = ends.last else {
                    if rest.count > Self.longestLine { at += UInt64(rest.count); rest = Data() }   // no real entry is this long, let it go
                    return
                }
                var from = 0
                for e in ends { if e > from { autoreleasepool { take(rest[from..<e], path) } }; from = e + 1 }
                at += UInt64(last + 1)
                rest = Data(rest[(last + 1)...])               // a half-written line waits for next time
            }
        }
        offset[path] = (at, id)
    }

    /// Where the lines end. A day's files can hold hundreds of megabytes, so this and the search below go straight to the bytes.
    private static func ends(_ d: Data) -> [Int] {
        d.withUnsafeBytes { b in
            guard let base = b.baseAddress else { return [] }
            var found: [Int] = [], at = 0
            while at < b.count, let hit = memchr(base + at, 10, b.count - at) { at = base.distance(to: UnsafeRawPointer(hit)) + 1; found.append(at - 1) }
            return found
        }
    }
    /// What a tool gave back can run to megabytes, and only the first words of any text matter here. So long texts are cut
    /// before the line is taken apart: at the first escape or after 256 bytes, and never inside a character.
    static func slim(_ line: Data) -> Data {
        guard line.count > 4096 else { return line }
        return line.withUnsafeBytes { b in
            let base = b.bindMemory(to: UInt8.self).baseAddress!, n = b.count
            var out = Data(capacity: 4096), kept = 0, at = 0          // kept: copied up to here
            while at < n, let open = memchr(base + at, 34, n - at) {
                let start = base.distance(to: open.assumingMemoryBound(to: UInt8.self)) + 1
                var end = start
                while true {                                          // the quote that closes it has an even number of backslashes before it
                    guard end < n, let q = memchr(base + end, 34, n - end) else { return line }
                    end = base.distance(to: q.assumingMemoryBound(to: UInt8.self))
                    var i = end; while i > start, base[i - 1] == 92 { i -= 1 }
                    if (end - i) % 2 == 0 { break }
                    end += 1
                }
                if end - start > 1024 {
                    var cut = start + 256
                    if let e = memchr(base + start, 92, 256) { cut = base.distance(to: e.assumingMemoryBound(to: UInt8.self)) }
                    while cut > start, base[cut] & 0xC0 == 0x80 { cut -= 1 }
                    out.append(base + kept, count: cut - kept); kept = end
                }
                at = end + 1
            }
            out.append(base + kept, count: n - kept)
            return out
        }
    }
    /// Whether a line may be something said by you or by Claude. Looks at the colons, which are far fewer than anything else one could look for.
    private static func said(_ d: Data) -> Bool {
        d.withUnsafeBytes { b in
            guard let base = b.baseAddress else { return false }
            var at = 6
            while at < b.count, let hit = memchr(base + at, 58, b.count - at) {
                let c = base.distance(to: UnsafeRawPointer(hit)); at = c + 1
                guard memcmp(base + c - 6, "\"type\"", 6) == 0 else { continue }
                while at < b.count, b[at] == 32 { at += 1 }
                if (b.count - at >= 6 && memcmp(base + at, "\"user\"", 6) == 0) || (b.count - at >= 11 && memcmp(base + at, "\"assistant\"", 11) == 0) { return true }
            }
            return false
        }
    }

    private func size(_ path: String) -> (UInt64, UInt64) {
        var s = stat()
        return stat(path, &s) == 0 ? (UInt64(max(0, s.st_size)), UInt64(s.st_ino)) : (0, 0)
    }

    /// We only ever stop right after a line, so anything else there means the file has been rewritten.
    private func endsLine(_ file: FileHandle, _ at: UInt64) -> Bool {
        guard at > 0 else { return true }
        try? file.seek(toOffset: at - 1)
        return (try? file.read(upToCount: 1))?.first == 10
    }

    /// At midnight the day's spending starts over and positions in old files are let go.
    private func roll() {
        let midnight = Calendar.current.startOfDay(for: clock())
        if midnight != day { day = midnight; spent = [:]; offset = [:]; newDay = true }
    }

    /// Session files can be hundreds of megabytes, so step back in blocks until a line turns up that is older than today and older than anyone is kept waiting.
    private func firstLineThatMatters(_ file: FileHandle, _ end: UInt64) -> UInt64 {
        let block: UInt64 = 8 << 20, since = min(day, clock() - Self.longestWait)
        var at = end
        while at > 0 {
            at = at > block ? at - block : 0
            try? file.seek(toOffset: at)
            guard let head = autoreleasepool(invoking: { try? file.read(upToCount: 1 << 20) }) else { return end }
            let ends = Self.ends(head), starts = [0] + ends.map { $0 + 1 }          // whole lines only
            let first = zip(starts, ends).dropFirst(at == 0 ? 0 : 1).lazy.compactMap { from, to in autoreleasepool { ((try? JSONSerialization.jsonObject(with: Self.slim(head[from..<to]))) as? [String: Any])?["timestamp"] as? String } }.compactMap(Self.time).first
            if let first, first < since {
                return at == 0 ? 0 : at + UInt64((head.firstIndex(of: 10).map { $0 - head.startIndex + 1 }) ?? 0)
            }
        }
        return 0
    }

    private func take(_ line: Data.SubSequence, _ path: String) {
        let short = Self.slim(line)
        guard Self.said(short), var d = try? JSONSerialization.jsonObject(with: short) as? [String: Any],
              let kind = d["type"] as? String, kind == "assistant" || kind == "user",
              let at = (d["timestamp"] as? String).flatMap(Self.time), var m = d["message"] as? [String: Any] else { return }
        if kind == "assistant", short.count < line.count, let all = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let said = all["message"] as? [String: Any] { (d, m) = (all, said) }          // what it runs is read to the end
        let parts = path.dropFirst(root.path.count + 1).split(separator: "/").map(String.init)
        guard parts.count > 1 else { return }
        let id = parts[1].replacingOccurrences(of: ".jsonl", with: ""), helper = parts.count > 2
        var s = sessions[id] ?? Session(since: at, seen: at)
        defer { sessions[id] = s }
        if s.project.isEmpty { s.project = Self.project(cwd: d["cwd"] as? String ?? "", folder: parts[0]) }
        if kind == "assistant", let u = m["usage"] as? [String: Any], at >= day {
            spent[m["id"] as? String ?? d["uuid"] as? String ?? UUID().uuidString] = (s.project, Self.cost(m["model"] as? String ?? "", u), ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"].reduce(0) { $0 + ((u[$1] as? NSNumber)?.intValue ?? 0) })   // one reply spans several lines, count it once
        }
        if !helper, let from = d["entrypoint"] as? String { s.away = !from.contains("desktop") }
        let blocks = m["content"] as? [[String: Any]] ?? []
        let stopped = blocks.contains { ($0["text"] as? String ?? $0["content"] as? String)?.hasPrefix("[Request interrupted") == true }
        let why = m["stop_reason"] as? String, finished = why != nil && !["pause_turn", "tool_use"].contains(why!)
        if helper {                                                // handing back its result is the last thing a helper does
            let back = blocks.contains { ["SubagentHandback", "StructuredOutput"].contains($0["name"] as? String ?? "") }, answer = blocks.contains { $0["type"] as? String == "tool_result" }
            s.helpers[path] = (at, kind == "assistant" ? back || finished : stopped || answer && s.helpers[path]?.over == true); return
        }
        let rested = s.state != "work" && s.state != "ask"
        defer { if rested && s.state == "work" { s.since = at } }   // a new round of work starts its own clock
        for b in blocks {                                           // several can run side by side, so keep count
            if b["type"] as? String == "tool_use", let t = b["id"] as? String ?? b["name"] as? String { s.tools.insert(t); if Self.questions.contains(b["name"] as? String ?? "") { s.asks.insert(t) } }
            if b["type"] as? String == "tool_result" { if let t = b["tool_use_id"] as? String { s.tools.remove(t); s.asks.remove(t) } else if s.tools.count == 1 { s.tools = []; s.asks = [] } }
        }
        defer { if s.state != "ask" { s.asks = [] } }
        if kind == "assistant" {
            let uses = blocks.filter { $0["type"] as? String == "tool_use" }, question = uses.last { Self.questions.contains($0["name"] as? String ?? "") }
            if s.state == "ask", !s.asks.isEmpty, question == nil, uses.isEmpty == false { return }          // something else runs beside the question, which still stands
            s.seen = at
            if let tool = question ?? uses.last {
                let name = tool["name"] as? String ?? ""
                s.state = question == nil ? "work" : "ask"
                s.step = Step.of(tool: name, input: tool["input"] as? [String: Any] ?? [:])
            } else if d["isApiErrorMessage"] as? Bool == true {
                s.state = "fail"; s.step = say("Stopped by an error", "因错误停止")
            } else if finished {
                s.state = "done"; s.tools = []
            } else {
                s.state = "work"; s.step = blocks.contains { $0["type"] as? String == "text" } ? Step.writing : Step.thinking
            }
        } else if d["isMeta"] as? Bool != true, d["isCompactSummary"] as? Bool != true {          // a summary of what went before is nobody asking
            let stands = s.state == "ask" && !s.asks.isEmpty
            if stopped { s.state = "done"; s.tools = []; s.helpers = [:]; s.seen = at; return }
            let result = blocks.contains { $0["type"] as? String == "tool_result" }
            if result, stands { return }          // some other tool came back, the question is still open
            let text = m["content"] as? String ?? blocks.first { $0["type"] as? String == "text" }?["text"] as? String ?? ""
            if ["<command-", "<local-command", "<bash-"].contains(where: text.hasPrefix) { return }          // typed for Claude Code itself; if it does start work, the next line says so
            defer { if s.state != "" { s.seen = at } }
            if result { s.state = "work"; s.step = Step.thinking; return }
            s.tools = []
            if text.hasPrefix("[Request interrupted") { s.state = "done"; s.helpers = [:] } else { s.state = "work"; s.step = Step.thinking; s.since = at }
        }
    }

    private struct Live: Decodable { var pid: Int32; var sessionId: String; var startedAt: Double; var status, waitingFor, hostSessionId, name, nameSource: String?; var statusUpdatedAt: Double? }
    /// Claude Code keeps one small file per running session and says in it when it waits for a permission, which the logs do not.
    /// It is not documented, so without the folder everything goes by the logs alone.
    public func meet(_ folder: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { live = nil; return }
        let notes = files.filter { $0.pathExtension == "json" }, read = notes.compactMap { f in (try? JSONDecoder().decode(Live.self, from: Data(contentsOf: f))) ?? live?.values.first { "\($0.pid).json" == f.lastPathComponent } }          // half written: as it was
        if read.isEmpty, !notes.isEmpty { live = nil; return }
        live = Dictionary(read.filter { Self.runs($0.pid, since: $0.startedAt / 1000) }.map { ($0.sessionId, $0) }) { $0.startedAt > $1.startedAt ? $0 : $1 }
        met.formUnion(read.map(\.sessionId))
    }
    /// A number is used again once its process is gone, so the process must also be as old as the file says.
    static func runs(_ pid: Int32, since: Double) -> Bool {
        var i = proc_bsdinfo(); let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return pid > 0 && proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size && Double(i.pbi_start_tvsec) < since + 5
    }

    /// Everything that went back and forth today. Good right after `snapshot`.
    public var tokens: Int { spent.values.reduce(0) { $0 + $1.tokens } }

    public func snapshot() -> (jobs: [Job], today: [Share]) {
        roll()
        if newDay { newDay = false; start() }                      // a move to another time zone changes what "today" covers, so count it again
        let now = clock()
        sessions = sessions.filter { live?[$0.key] != nil || now.timeIntervalSince($0.value.seen) < 13 * 3600 || $0.value.helpers.values.contains { now.timeIntervalSince($0.at) < 3600 } }
        let jobs = sessions.compactMap { id, s -> Job? in
            let l = live?[id], told = l?.statusUpdatedAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? s.seen
            if live != nil, l == nil, s.state != "fail", met.contains(id) || now.timeIntervalSince(s.seen) > 10 { return nil }          // it has quit; one that has just begun may not be listed yet
            if l?.status == "waiting", s.state != "ask" { return Job(id: id, project: s.project, step: l?.waitingFor == "permission prompt" ? say("Waiting for your OK", "等待批准") : say("Waiting for you", "等待回复"), state: .asking, since: told, away: s.away) }
            var s = s; if l?.status == "idle", s.state == "work", told > s.seen { s.state = "done" }          // stopped without a word in the log
            let helpers = s.helpers.values.filter { !$0.over && now.timeIntervalSince($0.at) < 20 * 60 }.count
            if s.state == "done", helpers > 0 { return Job(id: id, project: s.project, step: Step.left(helpers), since: s.since, away: s.away) }          // it has said its piece, its helpers have not
            let quiet = now.timeIntervalSince(([s.seen] + s.helpers.values.map(\.at)).max()!)
            // Nothing is written while a tool runs, so a long build gets longer. Unless Claude Code says it is busy, a killed session looks the same, hence the limits.
            guard s.state == "fail" ? quiet < 3600 : s.state == "ask" ? l != nil || quiet < Self.longestWait : s.state == "work" && (l?.status == "busy" || quiet < (!s.tools.isEmpty ? 2 * 3600 : 20 * 60)) else { return nil }
            return Job(id: id, project: s.project, step: s.step + (helpers > 0 && s.state == "work" ? Step.with(helpers) : ""), state: s.state == "ask" ? .asking : s.state == "fail" ? .failed : .working, since: s.state == "work" ? s.since : s.seen, away: s.away)
        }.map { j in var j = j; let l = live?[j.id]; if let n = l?.name, !n.isEmpty, l?.nameSource != "derived" { j.project = n }          // called what the Claude app calls it, several may share a folder
            if j.state == .asking, let was = waits[j.id], abs(was.timeIntervalSince(j.since)) < 3 { j.since = was }          // the log and the list time the same question a moment apart
            j.host = l?.pid; j.link = l?.hostSessionId; return j }.sorted { ($0.state == .asking ? 0 : 1, $0.since) < ($1.state == .asking ? 0 : 1, $1.since) }
        for j in jobs where j.state == .asking { waits[j.id] = j.since }
        var sum: [String: Double] = [:]
        for x in spent.values { sum[x.project, default: 0] += x.cost }
        return (jobs, shares(sum))
    }

    // MARK: small pure pieces

    /// The spelling of a path the system itself reports in file events ("/private/var", not "/var").
    public static func real(_ url: URL) -> URL {
        guard let p = realpath(url.path, nil) else {                  // not there yet: spell out the part that is
            return url.path == "/" ? url : real(url.deletingLastPathComponent()).appendingPathComponent(url.lastPathComponent)
        }
        defer { free(p) }
        return URL(fileURLWithPath: String(cString: p))
    }

    static func time(_ s: String) -> Date? {
        let n = s.prefix(23).split { !$0.isNumber }.compactMap { Int($0) }
        guard n.count >= 6, 2000...2200 ~= n[0], 1...12 ~= n[1], 1...31 ~= n[2], 0...23 ~= n[3], 0...59 ~= n[4], 0...60 ~= n[5] else { return nil }
        var t = tm(); t.tm_year = Int32(n[0] - 1900); t.tm_mon = Int32(n[1] - 1); t.tm_mday = Int32(n[2]); t.tm_hour = Int32(n[3]); t.tm_min = Int32(n[4]); t.tm_sec = Int32(n[5])
        return Date(timeIntervalSince1970: Double(timegm(&t)) + (n.count > 6 ? Double(n[6]) / 1000 : 0))
    }

    /// The session folder's name is the launch folder with every other character turned into "-". Walking up from the
    /// current folder until the names match gives the project even after the session has moved into a subfolder.
    static func project(cwd: String, folder: String) -> String {
        guard cwd.hasPrefix("/") else { return "" }
        var url = URL(fileURLWithPath: cwd), name = url.lastPathComponent
        while url.path != "/" {
            if String(url.path.utf16.map { u in (48...57).contains(u) || (65...90).contains(u) || (97...122).contains(u) ? Character(UnicodeScalar(UInt8(u))) : "-" }) == folder { name = url.lastPathComponent; break }
            url.deleteLastPathComponent()
        }
        return name.replacingOccurrences(of: #"-20\d{6}(-\w+)?$"#, with: "", options: .regularExpression)
    }

    /// Dollars per million tokens, used only to weigh token kinds against each other. Opus prices are the default.
    /// List prices of December 2026: input per million tokens, and what reading from the cache costs next to it. Output is five times input throughout.
    private static let prices: [(String, Double, Double)] = [
        ("fable-5-2", 8, 0.025), ("fable-5-1", 10, 0.025), ("fable", 10, 0.1), ("mythos-5-2", 8, 0.025), ("mythos-5-1", 10, 0.025), ("mythos", 10, 0.1),
        ("sonnet-5-6", 2, 0.05), ("sonnet-5-5", 2, 0.05), ("sonnet-5", 2, 0.1), ("sonnet", 3, 0.1), ("haiku-5-5", 0.1, 0.1), ("haiku", 1, 0.1),
        ("opus-5-6", 4, 0.05), ("opus-5-5", 4, 0.05), ("opus", 5, 0.1)]
    static func cost(_ model: String, _ u: [String: Any]) -> Double {
        let n = { (k: String) in (u[k] as? NSNumber)?.doubleValue ?? 0 }
        let fresh = n("input_tokens"), wrote = n("cache_creation_input_tokens"), again = n("cache_read_input_tokens")
        var (_, i, read) = prices.first { model.contains($0.0) } ?? ("", 4, 0.05)
        if model.contains("haiku-5-5"), fresh + wrote + again > 100_000 { i = 0.5 }
        if u["speed"] as? String == "fast" { i *= 2 }
        let hour = ((u["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"] as? NSNumber)?.doubleValue ?? 0
        return i * (fresh + (wrote - hour) * 1.25 + hour * 2 + again * read + n("output_tokens") * 5) / 1e6
    }
}
