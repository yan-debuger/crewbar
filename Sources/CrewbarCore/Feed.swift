import Foundation

/// Any tool can appear in Crewbar by writing one small JSON file into the feeds folder. See docs/feeds.md.
public struct Feed {
    private var firstSeen: [String: Date] = [:]                 // for jobs whose feed does not say when they began
    private var last: [String: (Int, Agent)] = [:]              // what each file said before
    public init() {}

    private struct File: Decodable {
        struct J: Decodable { var id: String?; var project: String; var step: String?; var state: String?; var since: Double? }
        struct S: Decodable { var name: String; var amount: Double }
        struct C: Decodable { var name, left: String; var ends: Double? }
        var id, name: String
        var app: String?
        var order: Int?
        var left, resets, read: Double?
        var jobs: [J]?
        var today: [S]?
        var credits: [C]?
    }

    private static func date(_ s: Double?) -> Date? { s.flatMap { 0...4e9 ~= $0 ? Date(timeIntervalSince1970: $0) : nil } }

    public mutating func agents(in folder: URL) -> [Agent] {
        var seen: [String: Date] = [:], names: Set<String> = [], now: [String: (Int, Agent)] = [:]
        defer { firstSeen = seen; last = now }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }.compactMap { url -> (Int, Agent)? in
            guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]), v.isRegularFile == true, (v.fileSize ?? 0) < 1 << 20 else { return nil }
            guard let data = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: data) else {          // half written: as it was, for a minute
                guard let was = last[url.path], let m = v.contentModificationDate, m.timeIntervalSinceNow > -60, names.insert(was.1.id).inserted else { return nil }
                for j in was.1.jobs { seen[j.id] = j.since }
                now[url.path] = was; return was
            }
            guard f.id.range(of: #"^[A-Za-z0-9_-][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil,      // it names a file and a link
                  names.insert(f.id).inserted else { return nil }          // two files with one id: the first by name counts
            var a = Agent(id: f.id, name: f.name, app: f.app)
            a.left = f.left.map { min(max($0 / 100, 0), 1) }
            a.resets = Self.date(f.resets)
            a.read = Self.date(f.read) ?? (f.left == nil ? nil : v.contentModificationDate)          // no date inside: the file's own
            var names: Set<String> = []
            a.credits = (f.credits ?? []).map { Credit($0.name, $0.left, ends: Self.date($0.ends)) }.filter { ($0.ends ?? .distantFuture) > Date() && names.insert($0.name).inserted }
                .enumerated().sorted { ($0.element.ends ?? .distantFuture, $0.offset) < ($1.element.ends ?? .distantFuture, $1.offset) }.map(\.element)
            a.blind = f.jobs == nil && a.credits.isEmpty
            a.jobs = (f.jobs ?? []).filter { $0.state == nil || Job.State(rawValue: $0.state!) != nil }.enumerated()          // "done" and the like are not jobs any more
               .map { i, j in
                var id = "\(f.id)/\(j.id ?? "\(j.project)-\(i)")"
                if seen[id] != nil { id += "#\(i)" }                  // the same id twice is still two rows
                let since = Self.date(j.since) ?? firstSeen[id] ?? Date()
                seen[id] = since
                return Job(id: id, project: j.project, step: j.step ?? "", state: j.state.flatMap(Job.State.init) ?? .working, since: since)
            }
            if !a.jobs.isEmpty, let m = v.contentModificationDate, m.timeIntervalSinceNow < -Agent.old { a.jobs = []; a.blind = true }          // whoever wrote this has stopped
            var sum: [String: Double] = [:]
            let current = v.contentModificationDate.map { $0 >= Calendar.current.startOfDay(for: Date()) } ?? true          // written yesterday, so not about today
            for s in f.today ?? [] where current && s.amount > 0 { sum[s.name, default: 0] += s.amount }
            a.today = shares(sum)
            now[url.path] = (f.order ?? 99, a)
            return now[url.path]
        }.sorted { ($0.0, $0.1.name) < ($1.0, $1.1.name) }.map(\.1)
    }
}
