import AppKit
import CrewbarCore

/// Asks each agent's own program what is left. They know the account, so Crewbar needs no sign-in, and nobody has to set anything up. The few without a program come further down.
final class Asker {
    /// Nothing in the menu turns this off: everybody wants the numbers. Whoever does not can say so once, with `defaults write com.yandebuger.crewbar silent -bool YES`.
    static var on: Bool { !UserDefaults.standard.bool(forKey: "silent") }
    private struct Way { let id: String, also: [String], last: [String], words: [String], sends: String?, own: [String: String], done: (Data) -> Bool, read: (Data) -> Reading?; var types: ((Data, [String]) -> String?)? = nil, heavy = false }
    private let queue = DispatchQueue(label: "crewbar.asker", qos: .utility, attributes: .concurrent), changed: () -> Void
    private let lock = NSLock()
    private var _said: [String: Reading] = [:], _here: Set<String> = [], _on: Set<String> = [], asked: [String: Date] = [:], failed: [String: Int] = [:], good: [String: String] = [:], met: Set<String> = [], looked = Date.distantPast, busy = 0
    var idle: Bool { lock.withLock { busy == 0 } }
    private let home = NSHomeDirectory(), folder: URL
    init(folder: URL, changed: @escaping () -> Void) { self.folder = folder; self.changed = changed; signal(SIGPIPE, SIG_IGN) }

    var said: [String: Reading] { lock.withLock { Self.on ? _said : [:] } }
    func fill(_ agents: [Agent]) -> [Agent] { let (here, on) = lock.withLock { (_here, _on) }; return Tool.fill(Reading.fill(agents, with: said), with: here, running: on) }

    /// `age`: how old an answer may be. Whoever could not answer is left alone longer each time, up to two hours, unless you are looking.
    func look(age: TimeInterval = 900) {
        lock.withLock { busy += 1 }
        queue.async { [self] in
            defer { lock.withLock { busy -= 1 } }
            var seen: Set<String> = []
            let ways = ways, live = Tool.running(), on = Set(live.keys), now = Date()
            lock.withLock { for p in live.values where p.hasPrefix("/") { met.insert((p as NSString).deletingLastPathComponent) } }
            let places = (Tool.places(home: home) + lock.withLock { met.sorted() }).filter { seen.insert($0).inserted && Tool.quiet($0, home: home) }
            var here: Set<String>?
            if now.timeIntervalSince(lock.withLock { looked }) > 300 { here = Set(Tool.all.filter { t in let w = ways.first { $0.id == t.id }; return t.find(in: places, also: (w?.also ?? []) + (w?.last ?? [])) != nil }.map(\.id)) }
            let news = lock.withLock { let was = (_here, _on); if let here { _here = here; looked = now }; _on = on; return was != (_here, _on) }
            if news { changed() }
            guard Self.on else { return }
            for w in ways {
                guard let tool = Tool.all.first(where: { $0.id == w.id }) else { continue }
                let all = (tool.every(in: places, also: w.also) + w.last).filter { w.id != "cursor" || Tool.isCursor($0) }, best = lock.withLock { good[w.id] }, copies = all.filter { $0 == best } + all.filter { $0 != best }
                guard !copies.isEmpty else { continue }
                let due = lock.withLock { () -> Bool in
                    if w.heavy, Strain.now > .none || now.timeIntervalSince(asked[w.id] ?? .distantPast) < (age < 900 ? 600 : 3600) { return false }
                    guard now.timeIntervalSince(asked[w.id] ?? .distantPast) >= (age < 900 ? age : failed[w.id].map { min(7200, 900 * pow(2, Double($0 - 1))) } ?? age) else { return false }
                    asked[w.id] = now; return true
                }
                guard due else { continue }
                lock.withLock { busy += 1 }
                queue.async { [self] in
                    defer { lock.withLock { busy -= 1 } }
                    var r: Reading?, by: String?
                    for c in copies.prefix(5) where r == nil { r = run(c, w, places).flatMap(w.read); by = c }          // an old copy may not know how to answer, the next one may
                    lock.withLock { if let r { good[w.id] = by; _said[w.id] = r; failed[w.id] = nil } else { failed[w.id, default: 0] += 1 } }
                    if r != nil { changed() }
                }
            }
        }
    }

    private var ways: [Way] {
        let codex = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex").map { ["\($0.path)/Contents/Resources/codex-cli/bin/codex", "\($0.path)/Contents/Resources/codex"] } ?? []
        let app = "\(home)/Library/Application Support/Claude/claude-code"          // the Claude app brings its own copy
        let cursor = folder.appendingPathComponent("cursor").path
        func inside(_ f: String) -> [String] { Tool.inside(f, home: home).map { f + "/" + $0 } }
        let claude = inside(app).flatMap { [$0] + inside($0) }.flatMap { ["\($0)/claude.app/Contents/MacOS/claude", "\($0)/claude"] }.filter { var d: ObjCBool = false; return Tool.quiet($0, home: home) && FileManager.default.fileExists(atPath: $0, isDirectory: &d) && !d.boolValue }
        return [
            Way(id: "codex", also: codex, last: [], words: ["app-server"], sends: Reading.askCodex, own: [:], done: Reading.codexIsDone, read: { Reading.codex($0) }),
            Way(id: "antigravity", also: [], last: [], words: ["usage", "--json"], sends: nil, own: ["AGY_CLI_DISABLE_AUTO_UPDATE": "true"], done: { _ in false }, read: { Reading.antigravity($0) }),
            // With a folder of its own it finds no history to go through, which takes it from twelve seconds of work to one. The empty name means: signed in as usual.
            Way(id: "claude", also: [], last: claude, words: ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--safe-mode"], sends: nil,
                own: ["CLAUDE_CONFIG_DIR": folder.appendingPathComponent("claude").path, "CLAUDE_SECURESTORAGE_CONFIG_DIR": "", "DISABLE_AUTOUPDATER": "1"], done: { _ in false }, read: { Reading.claude($0) }),
            // It needs a terminal and close to a gigabyte for a few seconds, so once an hour, and never while memory is short. Its settings and chats go in a folder of ours: nothing turns up among yours.
            // Left to itself it replaces the installed command with a new product a few seconds in, and signs you out. Asking must never change anything, so an older one that does not know the switch is not asked at all.
            Way(id: "cursor", also: [], last: [], words: ["--disable-auto-update"], sends: nil, own: ["TERM": "xterm-256color", "NO_OPEN_BROWSER": "1", "CURSOR_CONFIG_DIR": cursor + "/config", "CURSOR_DATA_DIR": cursor + "/data"],
                done: Reading.cursorIsDone, read: { Reading.cursor($0) }, types: { Reading.typeCursor($0, typed: $1, in: cursor) }, heavy: true)]
    }

    /// Runs it in an empty folder of ours, for half a minute at most, and hands back what it printed. It gets a session of its own, so whatever it starts goes when it goes.
    private func run(_ program: String, _ w: Way, _ places: [String]) -> Data? {
        let empty = folder.appendingPathComponent(w.id); try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        if w.types != nil { try? FileManager.default.removeItem(at: empty.appendingPathComponent("config/chats")) }          // it starts a chat each time, and nobody will read them
        var screen: (ours: Int32, theirs: Int32) = (-1, -1)
        if w.types != nil {
            var size = winsize(ws_row: UInt16(Reading.screen.rows), ws_col: UInt16(Reading.screen.columns), ws_xpixel: 0, ws_ypixel: 0)
            guard openpty(&screen.ours, &screen.theirs, nil, nil, &size) == 0 else { return nil }
            _ = fcntl(screen.ours, F_SETFD, FD_CLOEXEC)
        }
        let out = Pipe(), into = Pipe(), own = ProcessInfo.processInfo.environment, over = DispatchSemaphore(value: 0)
        let env = ["HOME", "USER", "LOGNAME", "TMPDIR", "SHELL", "HTTPS_PROXY", "HTTP_PROXY", "ALL_PROXY", "NO_PROXY"].reduce(into: ["LANG": "en_US.UTF-8", "PATH": (places + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")]) { $0[$1] = own[$1] }.merging(w.own) { $1 }

        var files: posix_spawn_file_actions_t?, how: posix_spawnattr_t?, normal = sigset_t(), none = sigset_t(), pid: pid_t = 0
        posix_spawn_file_actions_init(&files); posix_spawnattr_init(&how); defer { posix_spawn_file_actions_destroy(&files); posix_spawnattr_destroy(&how) }
        posix_spawn_file_actions_addchdir_np(&files, empty.path)
        if w.types != nil { posix_spawn_file_actions_adddup2(&files, screen.theirs, 0) } else if w.sends == nil { posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0) } else { posix_spawn_file_actions_adddup2(&files, into.fileHandleForReading.fileDescriptor, 0) }
        posix_spawn_file_actions_adddup2(&files, w.types != nil ? screen.theirs : out.fileHandleForWriting.fileDescriptor, 1); posix_spawn_file_actions_addopen(&files, 2, "/dev/null", O_WRONLY, 0)
        sigfillset(&normal); sigemptyset(&none); posix_spawnattr_setsigdefault(&how, &normal); posix_spawnattr_setsigmask(&how, &none)
        posix_spawnattr_setflags(&how, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        let fence = Tool.fenced(home: NSHomeDirectory())
        var words = (fence + [program] + w.words).map { strdup($0) } + [nil], vars = env.map { strdup("\($0)=\($1)") } + [nil]; defer { (words + vars).forEach { free($0) } }
        let began = posix_spawn(&pid, fence[0], &files, &how, &words, &vars) == 0
        if screen.theirs >= 0 { close(screen.theirs) }
        guard began else { if screen.ours >= 0 { close(screen.ours) }; return nil }
        try? out.fileHandleForWriting.close(); try? into.fileHandleForReading.close()

        var all = Data(); let lock = NSLock()
        if let types = w.types { all = talk(screen.ours, w, types) } else {
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; over.signal(); return }
            let stop = lock.withLock { all.append(d); return all.count > 4 << 20 || w.done(all) }; if stop { h.readabilityHandler = nil; over.signal() }
        }
        if let s = w.sends { try? into.fileHandleForWriting.write(contentsOf: Data(s.utf8)) }
        _ = over.wait(timeout: .now() + 30); out.fileHandleForReading.readabilityHandler = nil
        try? into.fileHandleForWriting.close()
        }

        // A moment to leave by itself, then a word to it and all it started, then the end.
        var reaped = false, status: Int32 = 0
        func gone() -> Bool { if !reaped { reaped = waitpid(pid, &status, WNOHANG) == pid }; return reaped && kill(-pid, 0) != 0 }
        defer { if screen.ours >= 0 { close(screen.ours) } }
        for (sign, tenths) in [(0, w.types == nil ? 5 : 0), (SIGTERM, 20), (SIGKILL, 10)] {
            if sign != 0 { kill(-pid, sign) }
            for _ in 0..<tenths { if gone() { return lock.withLock { all } }; usleep(100_000) }
        }
        return lock.withLock { all }
    }

    /// Reads what a program draws on its screen and types when it has come to rest.
    private func talk(_ screen: Int32, _ w: Way, _ types: (Data, [String]) -> String?) -> Data {
        var all = Data(), typed: [String] = [], piece = [UInt8](repeating: 0, count: 1 << 16), last = Date()
        let end = Date() + 30
        while Date() < end, all.count < 4 << 20 {
            var p = pollfd(fd: screen, events: Int16(POLLIN), revents: 0)
            if poll(&p, 1, 100) > 0 {
                let n = read(screen, &piece, piece.count); guard n > 0 else { break }          // it has left
                all.append(contentsOf: piece[..<n]); last = Date()
                if w.done(all) { break }
            } else if last.timeIntervalSinceNow < -0.4, let next = types(all, typed) {
                typed.append(next); last = Date()
                let whole = Array(next.utf8); guard write(screen, whole, whole.count) == whole.count else { break }          // half a word is not the word
            }
        }
        return all
    }
}
