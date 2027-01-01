import AppKit
import CoreServices
import CrewbarCore
import WidgetKit

/// Holds what the panel shows. Lives as long as the app does. Files tell us when they change, so nothing polls while the crew is quiet.
final class Store: ObservableObject {
    @Published private(set) var agents: [Agent] = []
    func who(_ a: Ask) -> Agent? { a.agent == "script" ? nil : agents.first { $0.id == a.agent } ?? Switch(rawValue: a.agent)?.agent }
    @Published var refused = false                                        // notifications are switched off for us

    private let log: ClaudeLog, codex: CodexLog, sessions: URL, feeds: URL, live: URL
    private let queue = DispatchQueue(label: "crewbar.reader", qos: .utility)
    private var faded: [Bool] = [], feed = Feed(), ready = false            // ready: today has been read, so an empty list means idle
    private(set) var notes: Notes?
    private lazy var radar = Radar { [weak self] in guard let self else { return }; queue.async { self.publish() } }
    private lazy var asker = Asker(folder: feeds.deletingLastPathComponent().appendingPathComponent("programs")) { [weak self] in guard let self else { return }; queue.async { self.publish() } }
    private(set) lazy var page = Page { [weak self] in self?.again() }
    /// The panel is being looked at, so an answer older than two minutes is asked for again.
    func refresh(age: TimeInterval = 120) { if !demo { asker.look(age: age); DispatchQueue.main.async { self.page.look(); Purse.shared.look(age: 600); Rooms.shared.look(age: 600) } } }
    func again() { queue.async { self.publish() } }
    private var waiting: [() -> Void]? = []                               // clicks that came before the first reading, nil from then on
    func whenRead(_ f: @escaping () -> Void) { if waiting == nil || demo { f() } else { waiting?.append(f) } }
    private var stream: FSEventStreamRef?, tidy: DispatchSourceTimer?

    init(demo: Bool = false) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        sessions = ClaudeLog.real(home.appendingPathComponent(".claude/projects"))
        let folder = home.appendingPathComponent("Library/Application Support/Crewbar/feeds")
        codex = CodexLog(home: home.appendingPathComponent(".codex"), memory: folder.deletingLastPathComponent().appendingPathComponent("codex.json"))
        live = ClaudeLog.real(home.appendingPathComponent(".claude/sessions"))   // Claude Code lists what is running here
        if demo { feeds = folder; log = ClaudeLog(root: sessions); agents = Demo.agents; Purse.shared.start(); return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        feeds = ClaudeLog.real(folder)
        log = ClaudeLog(root: sessions)
        notes = Notes(); let again = { [weak self] in _ = self?.again() }; Purse.shared.changed = again; Rooms.shared.changed = again; DispatchQueue.main.async { Purse.shared.start(); Rooms.shared.start() }
        let wake = { [weak self] (_: Notification) in guard let self else { return }; queue.async { self.publish() } }     // after a night asleep, do not show yesterday
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil, using: wake)
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: nil, using: wake)
        watch()                                                              // listen first, so nothing written during the first read is lost
        asker.look()
        queue.async { [self] in publish(); log.meet(live); log.start(); ready = true;         // allowances show at once, jobs as soon as today has been read
            malloc_zone_pressure_relief(nil, 0); publish() }
        let t = DispatchSource.makeTimerSource(queue: queue)                 // lets silent sessions fade and midnight pass
        t.schedule(deadline: .now() + 30, repeating: 30, leeway: .seconds(5)); t.setEventHandler { [weak self] in
            guard let self else { return }
            if stream == nil { watch(); log.start() }                        // no file events: try again, and look for ourselves meanwhile
            asker.look(); DispatchQueue.main.async { Purse.shared.look(); Rooms.shared.look() }; publish(); malloc_zone_pressure_relief(nil, 0)                   // reading long sessions leaves empty blocks behind, hand them back
        }; t.resume(); tidy = t
    }

    private func watch() {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let changed: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            let store = Unmanaged<Store>.fromOpaque(info!).takeUnretainedValue()
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            for p in Set(list) where p.hasPrefix(store.sessions.path + "/") { store.log.read(p) }
            if (0..<count).contains(where: { flags[$0] & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 }) { store.log.start() }   // macOS dropped some events
            store.publish()
        }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
        guard let s = FSEventStreamCreate(nil, changed, &context, [sessions.path, feeds.path, live.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.15, FSEventStreamCreateFlags(flags)) else { return }
        FSEventStreamSetDispatchQueue(s, queue)
        if FSEventStreamStart(s) { stream = s } else { FSEventStreamInvalidate(s); FSEventStreamRelease(s) }
    }

    /// For a question nobody will answer, such as one left in a closed terminal. A new one shows up as usual.
    private var dismissed = Set(UserDefaults.standard.stringArray(forKey: "dismissed") ?? []) { didSet { UserDefaults.standard.set(Array(dismissed), forKey: "dismissed") } }
    func dismiss(_ job: Job) { if demo { return }; queue.async { [self] in dismissed.insert(job.mark); publish() } }

    /// Runs on the reader queue. A feed with the id "claude" can add the allowance; jobs and today come from the log.
    private func publish() {
        var all = feed.agents(in: feeds)
        if ready { log.meet(live) }
        let own = log.snapshot()
        if all.contains(where: { $0.id == "claude" }) || FileManager.default.fileExists(atPath: sessions.path) {
            var me = all.first { $0.id == "claude" } ?? Agent(id: "claude", name: "Claude Code", app: "com.anthropic.claudefordesktop")
            me.app = me.app ?? "com.anthropic.claudefordesktop"; me.blind = false; me.jobs = own.jobs; me.today = own.today; me.tokens = log.tokens > 0 ? log.tokens : nil
            all.removeAll { $0.id == "claude" }; all.insert(me, at: 0)
        }
        if let its = codex.snapshot(), !its.jobs.isEmpty || !its.today.isEmpty {          // quiet, it stays "open" or "not open": a long build is quiet too
            var it = all.first { $0.id == "codex" } ?? Agent(id: "codex", name: "Codex", app: "com.openai.codex")
            if it.jobs.isEmpty { it.jobs = its.jobs; it.blind = its.jobs.isEmpty }
            if it.today.isEmpty { it.today = its.today }
            if let i = all.firstIndex(where: { $0.id == "codex" }) { all[i] = it } else { all.append(it) }
        }
        let marks = Set(all.flatMap(\.jobs).map(\.mark))
        if ready, !dismissed.isSubset(of: marks) { dismissed.formIntersection(marks) }
        for i in all.indices { all[i].jobs.removeAll { dismissed.contains($0.mark) } }
        let ready = ready
        DispatchQueue.main.async { [self] in
            let all = Purse.shared.fill(Rooms.shared.fill(page.fill(asker.fill(radar.fill(all))))), old = all.map { $0.isStale() }
            if agents != all || faded != old { faded = old; agents = all }
            if ready { tellWidget(); notes?.update(all); let clicks = waiting; waiting = nil; clicks?.forEach { $0() } }
        }
    }
}

/// Hands the widget its numbers. macOS rations how often a widget may redraw, so only real news wakes it at once.
extension Store {
    private static var last: [String] = [], drawn: Set<String> = [], wrote = Date.distantPast, said: [Agent] = []
    private func tellWidget() {
        guard agents != Self.said || Self.wrote.timeIntervalSinceNow < -300 else { return }          // every five minutes even when quiet, to say we are still here
        let lapsed = Self.wrote.timeIntervalSinceNow < -Snapshot.trust            // asleep that long, the widget may have given up on us
        Self.said = agents; Self.wrote = Date()
        let now = Snapshot(agents.filter { !$0.loose && !$0.found }), folder = Snapshot.folder(home: FileManager.default.homeDirectoryForCurrentUser)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var full = NSRect(x: 0, y: 0, width: 128, height: 128)
        for a in agents {
            let file = folder.appendingPathComponent("\(a.id).png")
            if !Self.drawn.contains(a.id), let i = Icons.of(a), let big = i.cgImage(forProposedRect: &full, context: nil, hints: nil) { try? NSBitmapImageRep(cgImage: big).representation(using: .png, properties: [:])?.write(to: file); Self.drawn.insert(a.id) }          // once per launch, in case an app changed its icon
        }
        guard (try? now.write(folder)) != nil, lapsed || now.gist != Self.last else { return }
        Self.last = now.gist; WidgetCenter.shared.reloadAllTimelines()
    }
}

extension Store {
    func quit() {
        try? Snapshot(agents.filter { !$0.loose && !$0.found }, at: nil).write(Snapshot.folder(home: FileManager.default.homeDirectoryForCurrentUser)); WidgetCenter.shared.reloadAllTimelines()
    }
}

enum Icons {
    /// Brings up the agent's app. Claude has a link of its own to whichever session is waiting for an answer.
    static func open(_ a: Agent, for job: Job? = nil) {
        guard let url = place(of: job, by: a) else { return }
        // Straight to the session, or to whichever is waiting. An older Claude app does not name its sessions.
        let asks = (job.map { [$0] } ?? a.jobs).contains { $0.state == .asking && !$0.away }
        let page = job?.away == true ? nil : job?.link.map { "continue?session=" + $0 } ?? (a.id == "claude" && asks ? "needs-input" : nil)
        if let page, let link = URL(string: "claude://code/\(page)") { NSWorkspace.shared.open([link], withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration()) }
        else { NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()); if let job, job.away, let pid = job.host { Tab.show(Tab.tty(of: pid), in: url) } }
    }
    /// Where a job can be picked up: the agent's own app, or the app its terminal belongs to.
    static func place(of job: Job?, by agent: Agent) -> URL? { if let job, job.away { host(of: job)?.bundleURL } else { app(of: agent) } }
    /// Asked somewhere other than the agent's own app, such as in a terminal. One that can't be placed did not come from the app either; Claude's log knows better.
    static func elsewhere(_ ask: Ask, _ agent: Agent, _ job: Job?) -> Bool {
        guard let home = ask.home else { return ask.agent == "claude" ? job?.away == true : true }
        return path(home) != app(of: agent).map(path)
    }
    /// Goes to where it was asked. When nobody can tell where that is, nothing opens: the wrong app is worse than none.
    static func show(_ ask: Ask, _ agent: Agent?, _ job: Job?) {
        guard let agent else { return }
        if !elsewhere(ask, agent, job) { open(agent, for: job) } else if let home = ask.home { NSWorkspace.shared.openApplication(at: home, configuration: NSWorkspace.OpenConfiguration()); Tab.show(ask.tty, in: home) }
    }
    /// Up the family tree until there is an app with a Dock icon. None for a session under tmux or over ssh.
    static func host(of job: Job) -> NSRunningApplication? {
        var pid = job.host ?? 0
        for _ in 0..<12 where pid > 1 {
            if let a = NSRunningApplication(processIdentifier: pid), a.activationPolicy == .regular { return a }
            var i = proc_bsdinfo(); let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size else { return nil }
            pid = Int32(i.pbi_ppid)
        }
        return nil
    }
    /// ", in Terminal" for a job that is not in the agent's own app.
    static func whereabouts(_ j: Job) -> String { guard j.away else { return "" }; return host(of: j)?.localizedName.map { say(", in \($0)", $0.allSatisfy(\.isASCII) ? "，在 \($0) 中" : "，在\($0)中") } ?? say(", in another app", "，在其他 App 中") }
    static func app(of agent: Agent) -> URL? {
        guard let name = agent.app, !name.contains("/") else { return nil }
        if let k = found[name] { return k }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { found[name] = url; return url }
        let places = ["/Applications", NSHomeDirectory() + "/Applications"].map { URL(fileURLWithPath: "\($0)/\(name).app") }
        guard let url = places.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return nil }
        found[name] = url; return url
    }
    /// An app kept on the desktop goes by its file name: reading more would make macOS ask you for permission.
    static func calm(_ url: URL) -> Bool { Tool.quiet(url.path, home: NSHomeDirectory()) }
    static func name(_ url: URL) -> String { calm(url) ? FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") : url.deletingPathExtension().lastPathComponent }
    static func path(_ url: URL) -> String { calm(url) ? url.resolvingSymlinksInPath().path : url.path }
    private static var kept: [String: NSImage] = [:], found: [String: URL] = [:]
    /// The icon of the app as installed on this Mac. No logos ship with Crewbar.
    static func of(_ agent: Agent) -> NSImage? {
        if let k = agent.app.flatMap({ kept[$0] }) { return k }
        guard let app = agent.app, let url = Self.app(of: agent), calm(url) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path); icon.size = NSSize(width: 64, height: 64)
        kept[app] = icon
        return icon
    }
    /// How an icon fills its picture: the usual rounded square with a margin, something else with a margin, or right up to the edge.
    enum Cut { case square, free, full }
    private static var cuts: [ObjectIdentifier: Cut] = [:]                 // the icons above are kept for good, so the name of one stays its own
    static func cut(_ icon: NSImage) -> Cut {
        if let c = cuts[ObjectIdentifier(icon)] { return c }
        let c = look(icon); cuts[ObjectIdentifier(icon)] = c; return c
    }
    private static func look(_ icon: NSImage) -> Cut {
        let n = 64
        guard let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return .full }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: b)
        icon.draw(in: NSRect(x: 0, y: 0, width: n, height: n)); NSGraphicsContext.restoreGraphicsState()
        func solid(_ x: Int, _ y: Int) -> Bool { (b.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.6 }
        if (0..<n).contains(where: { i in (0..<5).contains { solid($0, i) || solid(n - 1 - $0, i) || solid(i, $0) } }) { return .full }          // not below: that is where the shadow falls
        let corners = [(11, 11), (52, 11), (11, 52), (52, 52)], sides = [(8, 32), (55, 32), (32, 8), (32, 55)]          // solid in a rounded square, empty beside a circle
        return (corners + sides).allSatisfy { solid($0.0, $0.1) } ? .square : .free
    }
}

enum Demo {
    static let folder = NSHomeDirectory() + "/Projects/Tide Tables"
    static func make(_ tool: String, _ input: [String: Any], agent: String = "claude") -> Ask { Ask(agent: agent, try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "1", "cwd": folder, "tool_name": tool, "tool_input": input]))! }
    static var ask: Ask {
        let args = CommandLine.arguments
        if args.contains("--risky") { return make("Bash", ["command": "rm -rf build && npm run build", "description": say("Start again from a clean build", "清掉旧的构建，重新来一遍")]) }
        if args.contains("--edit") { var a = make("Edit", ["file_path": folder + "/Sources/Tide.swift", "old_string": "let high = heights.max()", "new_string": "let high = heights.max() ?? 0\nlet low = heights.min() ?? 0"]); a.care = nil; return a }
        if args.contains("--long") { return make("Bash", ["command": (1...24).map { "python3 tools/tide.py --station \($0) --year 2027 > out/station-\($0).csv" }.joined(separator: "\n")]) }
        var a = make("Bash", ["command": "git push origin main", "description": say("The tests pass, ready to share", "测试已通过，可以推送")])
        if args.contains("--spared") { a = make("Bash", ["command": "npm test"]); a.spared = 12 }
        return a
    }
    static var agents: [Agent] {
        let now = Date()
        func a(_ id: String, _ name: String, _ app: String, _ left: Double, _ jobs: [Job], _ today: [Share], read: Double = 60) -> Agent {
            var x = Agent(id: id, name: name, app: app); x.left = left; x.resets = now + 2.4 * 86400; x.read = now - read; x.jobs = jobs; x.today = today
            if id == "codex" { x.tokens = 12_600_000 }
            if id == "claude" { x.tokens = 48_200_000; x.limits = Reading([Limit(say("5-hour", "5 小时"), 0.86, resets: now + 2.1 * 3600), Limit(say("Weekly", "每周"), left, resets: x.resets)]).limits }
            if id == "claude", CommandLine.arguments.contains("--pace") { x.left = 0.3; x.resets = now + 2.6 * 3600; x.limits = Reading([Limit(say("5-hour", "5 小时"), 0.3, resets: x.resets, lasts: 5 * 3600), Limit(say("Weekly", "每周"), left, resets: now + 2.4 * 86400, lasts: 7 * 86400), Limit(say("Gemini, Weekly", "Gemini，每周"), 0.35, resets: now + 5 * 86400, lasts: 7 * 86400)]).limits; x.jobs = [] }
            x.open = true
            return x
        }
        var loose = Agent(id: "loose", name: say("Credits", "其他额度"))
        loose.credits = [
            Credit(say("OpenAI trial", "OpenAI 试用金"), "$118", ends: min(now + 3600, Calendar.current.startOfDay(for: now) + 86399)),
            Credit(say("Claude gift", "Claude 赠送"), "$25", ends: now + 86400),
            Credit(say("Image credits", "出图点数"), say("320", "320 点"), ends: now + 2 * 86400),
            Credit(say("Midjourney", "Midjourney"), say("120 uses", "120 次"), ends: now + 5 * 86400),
            Credit(say("Trial tokens", "试用 Token"), "2.4M", ends: now + 20 * 86400),
            Credit(say("Gemini gift", "Gemini 赠送"), "$50", ends: now + 36 * 86400),
            Credit(say("Voice points", "语音点数"), say("800 pts", "800 点"), ends: now + 60 * 86400),
            Credit(say("OpenRouter", "OpenRouter"), "$12"),
            Credit(say("Console", "控制台余额"), "$4.50")]
        func blind(_ id: String, _ name: String, _ app: String) -> Agent { var x = Agent(id: id, name: name, app: app); x.blind = true; x.open = id != "qwen"; return x }
        return [          // only what Crewbar can really find out: a picture must not promise more
            a("claude", "Claude Code", "com.anthropic.claudefordesktop", 0.72, [
                Job(id: "1", project: "Tide Tables", step: say("Waiting for you", "等待回复"), state: .asking, since: now - 140),
                Job(id: "2", project: "Paper Garden", step: say("Editing Garden.swift", "正在编辑 Garden.swift"), since: now - 754),
                Job(id: "3", project: "Field Notes", step: say("Running pytest, 2 subagents", "正在运行 pytest，2 个子代理"), since: now - 48)],
              [Share("Paper Garden", 0.52), Share("Field Notes", 0.31), Share("Tide Tables", 0.17)]),
            a("codex", "Codex", "ChatGPT", 0.41, [], []),
            a("cursor", "Cursor", "Grok Build", 0.88, [], [], read: 300),
            a("antigravity", "Antigravity", "Antigravity", 0.17, [], [])] + (CommandLine.arguments.contains("--five") ? [a("gemini", "Gemini", "Gemini", 0.99, [], [])] : []) + (chinese ? [blind(CommandLine.arguments.contains("--five") ? "kimi" : "gemini", CommandLine.arguments.contains("--five") ? "Kimi" : "Gemini", CommandLine.arguments.contains("--five") ? "Kimi" : "Gemini"),
            blind("doubao", say("Doubao", "豆包"), "DoubaoWork"), blind("qwen", say("Qwen", "千问办公"), "QwenWorkCN"), blind("workbuddy", "WorkBuddy", "WorkBuddy AI")] : []) + [loose]
    }
}
