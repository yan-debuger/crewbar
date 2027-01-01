import Foundation
import SQLite3

/// What Codex keeps about its own threads: name, folder, tokens and times, from the one table it has for them, opened for reading only. The
/// conversations themselves are in other files. Of those only the time of the last change is looked at, never what they say.
public final class CodexLog {
    struct Row: Equatable { var id, name, cwd, file, source: String; var tokens: Int; var made, moved: Date; var put = false }
    /// Codex counts a thread's tokens from its first day on. So the count a thread had when the day began is kept, and today is what came after.
    struct Book: Codable, Equatable { var day = Date.distantPast; var base: [String: Int] = [:], seen: [String: Int] = [:] }
    /// It says when it starts but not when it is done, so a thread that has not written for this long is taken to rest.
    static let still: TimeInterval = 120
    private let home, memory: URL, clock: () -> Date
    private var book: Book, since: [String: Date] = [:], rows: [Row] = [], stamp: [Date?] = []
    public init(home: URL, memory: URL, clock: @escaping () -> Date = Date.init) {
        (self.home, self.memory, self.clock) = (home, memory, clock)
        book = (try? Data(contentsOf: memory)).flatMap { try? JSONDecoder().decode(Book.self, from: $0) } ?? Book()
    }

    /// Nil when Codex keeps no such table here, or keeps it in a way we don't know.
    public func snapshot() -> (jobs: [Job], today: [Share])? {
        guard let db = Self.newest(home) else { return nil }
        let now = clock(), day = Calendar.current.startOfDay(for: now), marks = [db.path, db.path + "-wal"].map(Self.changed)
        if marks != stamp || book.day != day { guard let r = Self.read(db) else { return nil }; rows = r; stamp = marks; count(day) }
        var sum: [String: Double] = [:]
        for r in rows { let n = r.tokens - (book.base[r.id] ?? r.tokens); if n > 0 { sum[Self.folder(r), default: 0] += Double(n) } }
        let busy = rows.filter { r in !r.put && !r.source.hasPrefix("{") && now.timeIntervalSince(max(r.moved, Self.changed(r.file) ?? r.moved)) < Self.still }          // a helper works for another thread, which is listed itself
        since = busy.reduce(into: [:]) { $0[$1.id] = since[$1.id] ?? max($1.made, min(now, $1.moved)) }
        let jobs = busy.map { Job(id: "codex " + $0.id, project: $0.name.isEmpty ? Self.folder($0) : $0.name, step: say("Working", "正在处理"), since: since[$0.id]!, away: $0.source != "vscode") }
        return (jobs.sorted { ($0.since, $0.id) < ($1.since, $1.id) }, shares(sum))
    }

    private func count(_ day: Date) {
        let old = book
        if book.day != day { book.base = book.seen; book.day = day }          // what was there when Crewbar last looked, which is midnight if it was open
        for r in rows where book.base[r.id] == nil { book.base[r.id] = r.made >= day ? 0 : r.tokens }          // an older one never seen before: better too little than all of its days
        book.seen = Dictionary(rows.map { ($0.id, $0.tokens) }) { a, _ in a }; book.base = book.base.filter { book.seen[$0.key] != nil }
        if book != old, let d = try? JSONEncoder().encode(book) { try? d.write(to: memory, options: .atomic) }
    }

    /// Codex works in its own app through an editor's door, which is what it calls "vscode". Chats without a project each get a folder of their own.
    static func folder(_ r: Row) -> String {
        if r.cwd.hasPrefix(NSHomeDirectory() + "/Documents/Codex/") || r.cwd == NSHomeDirectory() { return say("Chats", "对话") }
        let n = (r.cwd as NSString).lastPathComponent; return n.isEmpty || n == "/" ? say("Chats", "对话") : n
    }
    static func changed(_ path: String) -> Date? { var s = stat(); return stat(path, &s) == 0 ? Date(timeIntervalSince1970: TimeInterval(s.st_mtimespec.tv_sec) + TimeInterval(s.st_mtimespec.tv_nsec) / 1e9) : nil }
    /// state_5.sqlite today. The number goes up when Codex changes the table.
    static func newest(_ home: URL) -> URL? {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        return all.compactMap { n in n.hasPrefix("state_") && n.hasSuffix(".sqlite") ? Int(n.dropFirst(6).dropLast(7)).map { ($0, n) } : nil }.max { $0.0 < $1.0 }.map { home.appendingPathComponent($0.1) }
    }
    static func read(_ file: URL) -> [Row]? {
        var db: OpaquePointer?, q: OpaquePointer?
        // With Codex closed there is no -wal beside it, and opening it the usual way would make one. Nobody writes then, so it can be taken as it is.
        let path = file.path.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "/._-"))) ?? file.path
        let uri = "file:\(path)?" + (FileManager.default.fileExists(atPath: file.path + "-wal") ? "mode=ro" : "immutable=1")
        defer { sqlite3_finalize(q); sqlite3_close(db) }
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 200)
        guard sqlite3_prepare_v2(db, "SELECT id, name, cwd, rollout_path, source, tokens_used, created_at, updated_at, archived FROM threads ORDER BY updated_at DESC LIMIT 2000", -1, &q, nil) == SQLITE_OK else { return nil }
        var out: [Row] = []
        func text(_ i: Int32) -> String { sqlite3_column_text(q, i).map { String(cString: $0) } ?? "" }
        func time(_ i: Int32) -> Date { Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(q, i))) }
        while true {
            let r = sqlite3_step(q)
            if r == SQLITE_DONE { return out }
            guard r == SQLITE_ROW else { return nil }          // half a list would look like a quiet day
            let name = text(1).split(whereSeparator: \.isNewline).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
            out.append(Row(id: text(0), name: name.count > 60 ? name.prefix(59) + "…" : name, cwd: text(2), file: text(3), source: text(4), tokens: Int(sqlite3_column_int64(q, 5)), made: time(6), moved: time(7), put: sqlite3_column_int64(q, 8) != 0))
        }
    }
}
