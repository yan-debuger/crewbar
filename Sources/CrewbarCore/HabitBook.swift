import Foundation

/// The habits, kept on disk, and a line for every answer: the ones you gave, and the ones that were given for you. Nothing here leaves the Mac.
public final class HabitBook {
    /// Whose answer it was. `timed`: let through because everything was, for a while, and not because its kind always is.
    public enum By: String { case habit = "", timed = "t", yes = "y", no = "n" }
    public struct Entry: Identifiable, Equatable {
        public let id: Int, at: Date, place: String, sort: String, what: String
        public var by = By.habit, gist = "", agent = ""                   // the last two came later, so older lines go without
        /// Given for you, without a card.
        public var unasked: Bool { by == .habit || by == .timed }
        public var timed: Bool { by == .timed }
        public var key: String { place + "\n" + sort }
        public var project: String { (place as NSString).lastPathComponent }
        public init(id: Int, at: Date, place: String, sort: String, what: String, by: By = .habit, gist: String = "", agent: String = "") { self.id = id; self.at = at; self.place = place; self.sort = sort; self.what = what; self.by = by; self.gist = gist; self.agent = agent }
    }
    /// The record keeps its last few hundred lines, so the file stays a few dozen kilobytes at most.
    public static let lines = 400, room = 96_000
    private let folder: String?
    private var file: URL? { folder.map { URL(fileURLWithPath: $0 + "/habits.json") } }
    private var record: URL? { folder.map { URL(fileURLWithPath: $0 + "/allowed.tsv") } }
    private let lock = NSLock()
    private var all: [String: Habit] = [:]
    private var read: [Entry]?                                            // the record as last read, until a line is added
    /// Told after anything changed, on the thread where it did.
    public var changed: () -> Void = {}

    /// With no folder nothing is read or written, and what it is given here is all there is: something to look at.
    public init(folder: String?, habits: [String: Habit] = [:], entries: [Entry] = []) {
        self.folder = folder
        if let file { if let d = try? Data(contentsOf: file), let a = try? JSONDecoder().decode([String: Habit].self, from: d) { all = a } }
        else { all = habits; read = entries }
    }

    /// Never there for others to read, not even while it is being written.
    private func put(_ d: Data, to: URL) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let new = to.path + ".new"; unlink(new)
        guard FileManager.default.createFile(atPath: new, contents: d, attributes: [.posixPermissions: 0o600]) else { return }
        if rename(new, to.path) != 0 { unlink(new) }
    }
    private func save() { if let file, let d = try? JSONEncoder().encode(all) { put(d, to: file) } }

    /// Nil when this one goes through unasked, which is written down. Otherwise how many of its kind did, if it is only asked to hear that this is still what you want.
    public func meets(_ ask: Ask, now: Date = Date()) -> Int? {
        guard let key = ask.habit else { return 0 }
        lock.lock()
        guard var h = all[key] else { lock.unlock(); return 0 }
        if h.asks(now: now) { lock.unlock(); return h.every == 0 ? h.passed : 0 }
        all[key] = h; save(); note(ask, now)
        lock.unlock(); changed()
        return nil
    }
    /// Your answer on the card. Says how often its kind is asked from now on, when that has just changed.
    public func answered(_ ask: Ask, _ yes: Bool, now: Date = Date()) -> Int? {
        guard let key = ask.habit else { return nil }
        lock.lock()
        var h = all[key] ?? Habit(); let next = h.answered(yes, out: Habit.sends(ask.sort ?? ""), now: now)
        all[key] = h == Habit() ? nil : h; save()
        lock.unlock(); changed()
        return next
    }
    /// At the door: nil when this one goes through unasked, by habit or because all that a click allows does for now. Either way it is written down.
    public func meets(_ ask: Ask, habits: Bool, pass until: Date, now: Date = Date()) -> Int? {
        guard let spared = habits ? meets(ask, now: now) : 0 else { return nil }
        if Pass.covers(ask, until: until, now: now) { passed(ask, now: now); return nil }          // your click, given for you. No habit comes of it
        return spared
    }
    /// Let through while everything a click allows was: written down like any other yes nobody gave, and no habit comes of it.
    public func passed(_ ask: Ask, now: Date = Date()) { told(ask, .timed, now: now) }
    /// Your own answer, once it has reached whoever asked. Written down whether or not habits are kept.
    public func told(_ ask: Ask, _ yes: Bool, now: Date = Date()) { told(ask, yes ? .yes : .no, now: now) }
    private func told(_ ask: Ask, _ by: By, now: Date) { lock.lock(); note(ask, now, by); lock.unlock(); changed() }
    /// Asked every time again.
    public func forget(_ key: String) { lock.lock(); all[key] = nil; save(); lock.unlock(); changed() }
    /// Those that are asked less than every time, the ones asked least first.
    public var kept: [(key: String, habit: Habit)] { lock.lock(); defer { lock.unlock() }; return all.filter { $0.value.every != 1 }.map { ($0.key, $0.value) }.sorted { ($0.habit.every, $0.key) < ($1.habit.every, $1.key) } }

    /// One line per answer: when, where, what kind, the words themselves with any key covered up, whose answer, and what it comes down to in plain words.
    private func note(_ ask: Ask, _ now: Date, _ by: By = .habit) {
        guard let record else { return }
        let flat = { (s: String) in s.replacingOccurrences(of: "\n", with: " \u{23CE} ").replacingOccurrences(of: "\t", with: " ") }
        var text = (try? String(contentsOf: record, encoding: .utf8)) ?? ""
        text += [String(Int(now.timeIntervalSince1970)), flat(ask.place), flat(ask.sort ?? ""), String(Gist.covered(flat(String(ask.what.prefix(4000)))).prefix(300)), by.rawValue, Gist.covered(flat(Gist.line(ask))), flat(ask.agent)].joined(separator: "\t") + "\n"
        if text.utf8.count > Self.room { text = text.split(separator: "\n").suffix(Self.lines).joined(separator: "\n") + "\n" }
        put(Data(text.utf8), to: record); read = nil
    }
    /// Newest first. Read when somebody looks.
    public var entries: [Entry] {
        lock.lock(); defer { lock.unlock() }
        if let read { return read }
        guard let record else { return [] }
        let rows = ((try? String(contentsOf: record, encoding: .utf8)) ?? "").split(separator: "\n")
        let all: [Entry] = rows.enumerated().compactMap { i, r in
            let f = r.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard (4...7).contains(f.count), let t = Double(f[0]) else { return nil }
            return Entry(id: i, at: Date(timeIntervalSince1970: t), place: f[1], sort: f[2], what: f[3], by: f.count > 4 ? By(rawValue: f[4]) ?? .habit : .habit, gist: f.count > 5 ? f[5] : "", agent: f.count > 6 ? f[6] : "")
        }.reversed()
        read = all; return all
    }
}
