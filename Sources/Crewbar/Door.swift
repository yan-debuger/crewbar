import AppKit
import CrewbarCore

/// Where crewbar-ask knocks. A question stays as long as its line does: answered elsewhere, or the session ended, and it is gone here too.
final class Door: ObservableObject {
    static let path = NSHomeDirectory() + "/Library/Application Support/Crewbar/ask.sock"
    @Published private(set) var asks: [Ask] = []
    @Published private(set) var waiting: [Queue.Place] = []              // commands in line for memory
    @Published private(set) var settled: [UUID: Answer] = [:]           // stays while the card is there to show it
    private var twice = false
    struct Answer: Equatable { let yes: Bool; var went: Bool?; var next: Int? }           // went: whether it got there, nil for as long as it takes. next: how often its kind is asked from now on, when this answer changed that
    private let queue = DispatchQueue(label: "crewbar.door", qos: .userInitiated)
    private var ear: DispatchSourceRead?, lines: [UUID: Int32] = [:]                      // lines: only touched on the queue
    private var line = Queue(), held: [UUID: (fd: Int32, helper: Int32, agent: Int32)] = [:], letIn: [(agent: Int32, at: Date)] = [], agents: [Int32: Date] = [:], last: Load?, clock: DispatchSourceTimer?          // so are these

    init(demo: Bool) {
        if demo, CommandLine.arguments.contains("--queue") { waiting = [("Paper Garden", "swift build -c release"), ("Field Notes", "npm test")].map { Queue.Place(agent: "claude", session: "", folder: $0, what: $1) } }
        if demo { if CommandLine.arguments.contains("--ask") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { var a = Demo.ask; if CommandLine.arguments.contains("--unboxed") { a.unboxed = true; a.care = .unboxed }; self.asks = [a]; if CommandLine.arguments.contains("--yes") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.answer(a, true) } } } }; return }
        signal(SIGPIPE, SIG_IGN)
        var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
        let p = Array(Self.path.utf8); guard p.count < MemoryLayout.size(ofValue: a.sun_path) else { return }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: p) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0), old = umask(0o077); defer { umask(old) }
        unlink(Self.path)
        guard withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0, listen(fd, 16) == 0 else { close(fd); NSLog("Crewbar cannot take questions: \(String(cString: strerror(errno)))"); return }
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        s.setEventHandler { [weak self] in let c = accept(fd, nil, nil); if c >= 0 { self?.hear(c) } }
        s.resume(); ear = s
    }

    private func hear(_ fd: Int32) {
        var who = uid_t(), group = gid_t()
        guard getpeereid(fd, &who, &group) == 0, who == getuid(), Self.ours(fd), fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { close(fd); return }
        var got = Data(), id: UUID?, block = [UInt8](repeating: 0, count: 65536)
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        // The helper may outlive whoever sent it. Nobody is waiting for that answer any more, so its question goes too.
        let end = Self.agent(fd).map { DispatchSource.makeProcessSource(identifier: $0.agent, eventMask: .exit, queue: queue) }
        end?.setEventHandler { s.cancel() }
        s.setEventHandler { [weak self] in
            let n = read(fd, &block, block.count)
            if n < 0, errno == EAGAIN || errno == EINTR { return }
            guard n > 0, id == nil else { s.cancel(); return }                            // hung up, or talks out of turn
            got.append(contentsOf: block[..<n])
            guard let end = got.firstIndex(of: 10) else { if got.count > 100 { s.cancel() }; return }
            let head = String(decoding: got[..<end], as: UTF8.self).split(separator: " ")
            guard head.count == 2, let size = Int(head[1]), size <= 4 << 20 else { s.cancel(); return }
            guard got.count - end - 1 >= size else { return }
            if head[0].hasPrefix("hold:") {
                guard let self, let start = Start(got[(end + 1)...]), let who = Self.agent(fd) else { s.cancel(); return }          // goes ahead
                agents[who.agent] = Self.born(who.agent)
                if Start.light(start.command) { s.cancel(); return }
                let p = Queue.Place(agent: String(head[0].dropFirst(5)), session: start.session, folder: start.folder, what: start.what); id = p.id; got = Data()
                held[p.id] = (fd, who.helper, who.agent); line.join(p); turn()
                if held[p.id] != nil { _ = write(fd, "w", 1) }
                return
            }
            guard let self, var ask = Ask(agent: String(head[0]), got[(end + 1)...]) else { s.cancel(); return }          // not a yes or no question: the usual prompt decides
            if ask.agent == "script" { ask.from = Self.caller(fd) }
            else if let who = Self.agent(fd) { var j = Job(id: "", project: "", step: "", since: Date()); j.host = who.agent; ask.home = Icons.host(of: j)?.bundleURL; ask.tty = Tab.tty(of: who.agent) }
            if !Quiet.on {          // what you always allow is asked less often, and in the end no more; for a while you picked, so is all that a click allows. Put off for now, Crewbar answers nothing by itself either
                guard let spared = Habits.shared.meets(ask) else { let d = Ask.answer(true); _ = d.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }; s.cancel(); return }
                ask.spared = spared
            }
            id = ask.id; lines[ask.id] = fd; got = Data()
            DispatchQueue.main.async { self.asks.append(ask) }
        }
        s.setCancelHandler { [weak self] in
            end?.cancel(); shutdown(fd, SHUT_RDWR); close(fd)
            guard let self, let id else { return }
            if held.removeValue(forKey: id) != nil { line.leave(id); turn() }
            if lines.removeValue(forKey: id) != nil { DispatchQueue.main.async { self.asks.removeAll { $0.id == id } } }
        }
        s.resume(); end?.resume()
    }

    // MARK: taking turns. All of it on the queue, so it works while the rest of the app is slow.

    private func turn() {
        letIn.removeAll { $0.at.timeIntervalSinceNow < -20 }
        agents = agents.filter { Self.born($0.key) == $0.value }          // everyone who has run a command, for as long as they are there
        if !line.places.isEmpty {
            let now = Load.read(under: Set(agents.keys), aside: Set(held.values.map(\.helper)))
            let strain = Strain.now, room = Queue.room(strain, memory: ProcessInfo.processInfo.physicalMemory)
            while let p = line.next(taken: now.taken(since: last, letIn: letIn, strain), room: room) { let one = held[p.id]; go(p.id); if let one { letIn.append((one.agent, Date())) } }
            if last.map({ now.at.timeIntervalSince($0.at) >= 0.8 }) ?? true { last = now }
        }
        if line.places.isEmpty { clock?.cancel(); clock = nil; last = nil }
        else if clock == nil { let c = DispatchSource.makeTimerSource(queue: queue); c.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200)); c.setEventHandler { [weak self] in self?.turn() }; c.resume(); clock = c }
        let shown = line.places.filter { $0.since.timeIntervalSinceNow < -1.5 }                    // a moment's wait is not worth a word
        DispatchQueue.main.async { if self.waiting != shown { self.waiting = shown } }
    }
    private func go(_ id: UUID) { if let one = held.removeValue(forKey: id) { shutdown(one.fd, SHUT_RDWR) } }
    /// You said now: no further questions.
    func start(_ p: Queue.Place) { waiting.removeAll { $0.id == p.id }; queue.async { [self] in if let one = held[p.id] { letIn.append((one.agent, Date())) }; line.leave(p.id); go(p.id); turn() } }

    private static func info(_ pid: Int32) -> proc_bsdinfo? { var i = proc_bsdinfo(); return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 ? i : nil }
    private static func born(_ pid: Int32) -> Date? { info(pid).map { Date(timeIntervalSince1970: Double($0.pbi_start_tvsec) + Double($0.pbi_start_tvusec) / 1e6) } }
    /// The agent that ran the hook: the first above the helper that is not a shell.
    private static func agent(_ fd: Int32) -> (helper: Int32, agent: Int32)? {
        var pid = pid_t(), size = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, var up = info(pid).map({ Int32($0.pbi_ppid) }) else { return nil }
        for _ in 0..<6 {
            guard up > 1, let i = info(up) else { return nil }
            let name = withUnsafeBytes(of: i.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if !["sh", "zsh", "bash", "dash", "fish"].contains(name.hasPrefix("-") ? String(name.dropFirst()) : name) { return (pid, up) }
            up = Int32(i.pbi_ppid)
        }
        return nil
    }

    /// Only the helper inside this very app may ask.
    private static func ours(_ fd: Int32) -> Bool {
        var pid = pid_t(), size = socklen_t(MemoryLayout<pid_t>.size), path = [CChar](repeating: 0, count: 4096)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, proc_pidpath(pid, &path, 4096) > 0 else { return false }
        return URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath() == URL(fileURLWithPath: Bundle.main.bundlePath + "/Contents/MacOS/crewbar-ask").resolvingSymlinksInPath()
    }

    /// Whoever ran the helper: its program, and the app it lives in.
    private static func caller(_ fd: Int32) -> String? {
        var pid = pid_t(), size = socklen_t(MemoryLayout<pid_t>.size), i = proc_bsdinfo(), path = [CChar](repeating: 0, count: 4096)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0, proc_pidpath(Int32(i.pbi_ppid), &path, 4096) > 0 else { return nil }
        var j = Job(id: "", project: "", step: "", since: Date()); j.host = Int32(i.pbi_ppid)
        let program = (String(cString: path) as NSString).lastPathComponent
        return Icons.host(of: j)?.localizedName.map { "\(program), \($0)" } ?? program
    }

    /// Hangs up without a word, and the usual prompt takes over. Some agents hold theirs back until then.
    func release(_ ask: Ask) { queue.async { [self] in if let fd = lines.removeValue(forKey: ask.id) { shutdown(fd, SHUT_RDWR) } }; asks.removeAll { $0.id == ask.id } }

    func answer(_ ask: Ask, _ yes: Bool) {
        guard settled[ask.id] == nil else { return }
        let next = Habits.shared.answered(ask, yes)
        if demo { print(yes ? "yes" : "no"); fflush(stdout) }          // for whoever tries the buttons from outside
        if demo, CommandLine.arguments.contains("--twice"), !twice { twice = true; DispatchQueue.main.asyncAfter(deadline: .now() + (next == nil ? 2 : 5)) { self.asks = [Demo.ask] } }          // and a second one, to see where it comes up
        settled[ask.id] = Answer(yes: yes, next: next)
        queue.async { [self] in
            var ok = demo
            if let fd = lines.removeValue(forKey: ask.id) { let d = Ask.answer(yes); ok = d.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == d.count; shutdown(fd, SHUT_RDWR) }
            if ok, !demo { Habits.shared.told(ask, yes) }          // only what went through is written down
            DispatchQueue.main.async { [ok] in self.settled[ask.id]?.went = ok }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (next == nil ? 1 : 4)) { [self] in asks.removeAll { $0.id == ask.id }; settled[ask.id] = nil }          // time to see that it went, and to read what changes
    }
    /// Asked less from now on, the card just said, and you would rather be asked every time.
    func keep(_ ask: Ask) { guard let key = ask.habit, settled[ask.id]?.next != nil else { return }; Habits.shared.forget(key); settled[ask.id]?.next = 1 }
    func shut() { unlink(Self.path) }
}

/// Lets an agent ask here. One line in its settings, put in and taken out by the user's own click.
enum Switch: String, CaseIterable {
    case claude, codex
    var name: String { self == .claude ? "Claude Code" : "Codex" }
    private var folder: String { ProcessInfo.processInfo.environment[self == .claude ? "CLAUDE_CONFIG_DIR" : "CODEX_HOME"] ?? NSHomeDirectory() + (self == .claude ? "/.claude" : "/.codex") }
    var file: URL { URL(fileURLWithPath: folder + (self == .claude ? "/settings.json" : "/hooks.json")).resolvingSymlinksInPath() }
    var here: Bool { FileManager.default.fileExists(atPath: folder) }
    private var text: String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
    var on: Bool { isOn(.permission) }
    /// Both of our lines are there, or at least one of them. From before the two came and went together, one may stand alone.
    var whole: Bool { Hookup.Event.allCases.allSatisfy(isOn) }
    var part: Bool { Hookup.Event.allCases.contains(where: isOn) }
    func isOn(_ e: Hookup.Event) -> Bool { Hookup.isOn(text, e) }
    private func command(_ e: Hookup.Event) -> String { Hookup.command(Bundle.main.bundlePath + "/Contents/MacOS/crewbar-ask", for: rawValue, e) }

    func turn(_ yes: Bool, _ e: Hookup.Event = .permission) throws { try turn(yes, [e]) }
    /// Several lines in one writing, so the file never stands half done.
    func turn(_ yes: Bool, _ events: [Hookup.Event]) throws {
        func read() throws -> String { FileManager.default.fileExists(atPath: file.path) ? try String(contentsOf: file, encoding: .utf8) : "" }
        var old = try read(), new = ""
        repeat { new = try events.reduce(old) { try yes ? Hookup.add(command($1), to: $0, $1) : Hookup.remove(from: $0, $1) }; let now = try read(); if now == old { break }; old = now } while true          // changed under our hands: start from what it says now
        guard new != old else { return }
        let mode = try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]
        try new.write(to: file, atomically: true, encoding: .utf8)
        if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path) }
    }

    /// Codex runs a hook only after its owner has said so once, and only Codex can ask that.
    var trusted: Bool { self != .codex || { let c = (try? String(contentsOfFile: folder + "/config.toml", encoding: .utf8)) ?? ""; return [folder + "/hooks.json", file.path].contains { Hookup.trusted(text, file: $0, config: c) } }() }

    /// Crewbar was moved: point our own line at where it is now.
    func mend() { for e in Hookup.Event.allCases where isOn(e) && !text.contains(Hookup.quoted(command(e))) { try? turn(false, e); try? turn(true, e) } }
    var agent: Agent { Agent(id: rawValue, name: name, app: self == .claude ? "com.anthropic.claudefordesktop" : "ChatGPT") }

    /// When no card comes. Claude Code asks for itself while you are looking at it; Codex never does, so its card always comes.
    static func looking(_ all: [Switch]) -> String {
        all.contains(.claude) ? say("While you are looking at Claude Code itself, it asks you there as before.", "你正看着 Claude Code 的时候不弹，它照旧自己问你。") : say("That goes for the moments you are looking at Codex, too.", "你正看着 Codex 的时候也一样。")
    }
    /// Asks first, in plain words.
    func ask() {
        let a = NSAlert(); let was = part                                     // a line left over from before counts: a click takes out whatever is there
        if !was {
            a.messageText = say("Connect \(name)?", "要连接 \(name) 吗？")
            a.informativeText = say("When it needs your OK, a card comes to you, whatever app you are in. ", "\(name) 需要你批准时，无论你在用哪个 App，卡片都会送到眼前。") + Self.looking([self]) + say(" Its heavy commands also take turns, so the Mac stays responsive.\n\nThis adds Crewbar’s own lines to \((file.path as NSString).abbreviatingWithTildeInPath). Turning it off in Crewbar’s settings takes them out again.", "较耗资源的命令也会排队运行，避免电脑卡顿。\n\n此功能会在 \((file.path as NSString).abbreviatingWithTildeInPath) 中添加 Crewbar 的设置，在 Crewbar 的设置里关掉就会移除。")
                + (self == .codex ? say("\n\nCodex then asks you once to trust the new hook, in its Settings under Hooks.", "\n\n随后请在 Codex 设置的 Hooks 中确认信任。") : say("\n\nOpen sessions usually pick it up. If one doesn’t, restart it.", "\n\n已打开的会话一般会直接生效，没生效就重开一次。"))
            a.addButton(withTitle: say("Connect", "连接")); a.addButton(withTitle: say("Not Now", "以后"))
            NSApp.activate()
            guard a.runModal() == .alertFirstButtonReturn else { UserDefaults.standard.set(true, forKey: "declined"); delegate.store.objectWillChange.send(); return }
        }
        if was { UserDefaults.standard.set(true, forKey: "declined") }          // turned off on purpose, so it is not offered again
        do { try turn(!was, Hookup.Event.allCases) } catch {                  // both lines come and go together: approving here, and taking turns
            let e = NSAlert(); e.alertStyle = .warning; e.messageText = say("\(name)’s settings weren’t changed", "\(name) 的设置未更改")
            e.informativeText = say("Crewbar couldn’t read \(file.path), so it changed nothing.", "Crewbar 无法识别 \(file.path) 的格式，因此未作更改。"); NSApp.activate(); e.runModal()
        }
        delegate.store.objectWillChange.send()
    }
}

/// Everything in one go: approvals and taking turns, for every agent that is here. And what is still missing after that.
enum Join {
    enum Step { case offer, trust }
    private static var here: [Switch] { Switch.allCases.filter { s in demo || s.here && !Hookup.Event.allCases.allSatisfy(s.isOn) } }          // those with something still to connect
    private static var names: String { here.map(\.name).joined(separator: say(" and ", " 和 ")) }
    static var step: Step? {
        if demo { return CommandLine.arguments.contains("--offer") ? .offer : CommandLine.arguments.contains("--trust") ? .trust : nil }
        if !Switch.codex.trusted { return UserDefaults.standard.bool(forKey: "untrusted") ? nil : .trust }
        return here.isEmpty || UserDefaults.standard.bool(forKey: "declined") ? nil : .offer
    }
    /// Put away by hand. The menu still has it.
    static func skip(_ s: Step) { UserDefaults.standard.set(true, forKey: s == .offer ? "declined" : "untrusted") }
    static var left: Step? { step ?? (!Switch.codex.trusted ? .trust : !here.isEmpty ? .offer : nil) }
    static func title(_ s: Step) -> String { s == .offer ? say("Approve from the Menu Bar", "在菜单栏批准请求") : say("One step left in Codex", "Codex 还差一步") }
    static func detail(_ s: Step) -> String {
        s == .offer ? say("Connect \(names)", "连接 \(names)") : app ? say("Trust Crewbar in Settings › Hooks", "在“设置 › Hooks”中信任 Crewbar") : say("Type /hooks in Codex to trust it", "在 Codex 中输入 /hooks 确认信任")
    }
    private static var app: Bool { Icons.app(of: Switch.codex.agent) != nil }
    static func go(_ s: Step) { s == .offer ? connect() : settings() }
    private static func settings() {          // Codex has no link to the page itself, only to its settings
        guard let url = Icons.app(of: Switch.codex.agent), let link = URL(string: "codex://settings") else {
            let a = NSAlert(); a.messageText = say("Type /hooks in Codex", "请在 Codex 中输入 /hooks"); a.informativeText = say("Then trust the lines that mention crewbar-ask. Codex asks this once.", "然后信任其中含有 crewbar-ask 的几行，只需一次。"); NSApp.activate(); a.runModal(); return
        }
        NSWorkspace.shared.open([link], withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration())
    }
    private static func connect() {
        let a = NSAlert(), files = here.map { ($0.file.path as NSString).abbreviatingWithTildeInPath }.joined(separator: say(" and ", " 和 "))
        a.messageText = say("Connect \(names)?", "要连接 \(names) 吗？")
        a.informativeText = say("When one needs your OK, a card comes to you, whatever app you are in. ", "连接后，它们需要你批准时，无论你在用哪个 App，卡片都会送到眼前。") + Switch.looking(here) + say(" Heavy commands take turns, so the Mac stays responsive.\n\nThis adds Crewbar’s own lines to \(files). Turn an agent off in Crewbar’s settings to take its lines out.", "较耗资源的命令会排队运行，避免电脑卡顿。\n\n此操作会在 \(files) 中添加 Crewbar 的设置，在 Crewbar 的设置里关掉就会移除。")
            + (here.contains(.codex) ? "\n\n" + (app ? say("Codex opens next. Trust Crewbar there once, in Settings under Hooks.", "接下来会打开 Codex，请在“设置 › Hooks”中信任 Crewbar，只需一次。") : say("Then type /hooks in Codex and trust Crewbar, once.", "随后请在 Codex 中输入 /hooks，信任 Crewbar，只需一次。")) : "")
        a.addButton(withTitle: say("Connect", "连接")); a.addButton(withTitle: say("Not Now", "以后")); NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn else { UserDefaults.standard.set(true, forKey: "declined"); delegate.store.objectWillChange.send(); return }
        let all = here
        UserDefaults.standard.removeObject(forKey: "untrusted")
        for s in all { do { try s.turn(true, Hookup.Event.allCases) } catch {
            let e = NSAlert(); e.alertStyle = .warning; e.messageText = say("\(s.name)’s settings weren’t changed", "\(s.name) 的设置未更改")
            e.informativeText = say("Crewbar couldn’t read \(s.file.path), so it changed nothing.", "Crewbar 无法识别 \(s.file.path) 的格式，因此未作更改。"); NSApp.activate(); e.runModal()
        } }
        if !Switch.codex.trusted { settings() }
        delegate.store.objectWillChange.send()
    }
}
