import CrewbarCore
import ServiceManagement
import SwiftUI

final class Login: ObservableObject {
    static let shared = Login()
    @Published private(set) var on = SMAppService.mainApp.status == .enabled
    /// It can also be changed in System Settings, so look again whenever the panel opens.
    func refresh() { on = SMAppService.mainApp.status == .enabled }
    func toggle(before alert: () -> Void) {
        if SMAppService.mainApp.status == .requiresApproval { alert(); SMAppService.openSystemSettingsLoginItems(); return }          // switched off there, so only there can it come back
        do { if on { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } } catch { alert(); NSApp.activate(); NSAlert(error: error).runModal() }
        refresh()
    }
}

let demo = CommandLine.arguments.contains("--demo")                      // a made-up crew, for screenshots and trying things out

final class Delegate: NSObject, NSApplicationDelegate {
    let store = Store(demo: demo)
    private(set) lazy var door = Door(demo: demo)
    private lazy var shell = Shell(store: store, door: door)
    func applicationDidFinishLaunching(_ n: Notification) {
        _ = shell; if !demo { shell.float(); Switch.allCases.forEach { $0.mend() } }
        let first = !demo && !UserDefaults.standard.bool(forKey: "met"); if first { UserDefaults.standard.set(true, forKey: "met") }          // the first time, show where it lives
        if demo || first { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.stage(); if demo, let i = CommandLine.arguments.firstIndex(of: "--settings") { let p = CommandLine.arguments.count > i + 1 ? CommandLine.arguments[i + 1] : ""; if p == "record" { Settings.record() } else if p == "tokens" { Settings.offers() } else { Settings.show(.init(rawValue: p)) }; return }; if !CommandLine.arguments.contains("--ask"), !CommandLine.arguments.contains("--strip") || CommandLine.arguments.contains("--over") { DispatchQueue.main.asyncAfter(deadline: .now() + (CommandLine.arguments.contains("--tour") ? 1.5 : 0)) { self.shell.open() } } } }
    }
    /// A plain backdrop of our own, so a screenshot shows the glass without showing anyone's desktop.
    private var backdrop: [NSWindow] = []
    private func stage() {
        defer { if CommandLine.arguments.contains("--strip") { shell.float() } }
        if demo { NSApp.appearance = NSAppearance(named: CommandLine.arguments.contains("--light") ? .aqua : .darkAqua) }
        guard CommandLine.arguments.contains("--stage"), let f = NSScreen.main?.frame else { return }
        let wall = LinearGradient(colors: [Color(red: 0.36, green: 0.5, blue: 0.72), Color(red: 0.86, green: 0.7, blue: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing).frame(width: f.width, height: f.height)
        func put(_ r: NSRect, _ level: NSWindow.Level, _ view: some View) {
            let w = NSWindow(contentRect: r, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = level; w.isReleasedWhenClosed = false; w.ignoresMouseEvents = true; w.contentView = NSHostingView(rootView: view.ignoresSafeArea()); w.orderFrontRegardless(); backdrop.append(w)
        }
        put(f, .floating, wall)
        if let (at, look) = shell.mark, at.height > 0 {          // the menu bar too, with nothing in it but our own bars
            let bar = NSRect(x: f.minX, y: at.minY, width: f.width, height: f.maxY - at.minY)
            put(bar, .screenSaver, ZStack(alignment: .topLeading) {
                wall; Color.black.opacity(0.12)
                HStack(spacing: 5) { Image(nsImage: look.image).foregroundStyle(.white); if look.loud { Text("\(look.count)").font(.system(size: 13).monospacedDigit()).foregroundStyle(.white) } }.frame(width: at.width, height: bar.height).offset(x: at.minX - f.minX)
            }.frame(width: bar.width, height: bar.height, alignment: .topLeading).clipped())
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { exit(0) }
        if CommandLine.arguments.contains("--tour") {                          // there and back, once slowly and once too fast, to look at how it moves
            func turn(_ id: String?) { NotificationCenter.default.post(name: .init("tour"), object: id) }
            func then(_ steps: [(Double, () -> Void)]) { guard let (wait, act) = steps.first else { return }; DispatchQueue.main.asyncAfter(deadline: .now() + wait) { act(); then(Array(steps.dropFirst())) } }          // one after the other: far-off timers are late by a tenth, and two close ones would fall together
            func key(_ code: UInt16, _ what: Int) { if let w = NSApp.keyWindow, let u = UnicodeScalar(what), let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: String(u), charactersIgnoringModifiers: String(u), isARepeat: false, keyCode: code) { w.sendEvent(e) } }
            func wheel(_ by: Int32) { if let w = NSApp.keyWindow, let c = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: by, wheel2: 0, wheel3: 0) { c.location = CGPoint(x: w.frame.midX, y: (NSScreen.main?.frame.height ?? 0) - w.frame.midY); if let e = NSEvent(cgEvent: c) { NSApp.sendEvent(e); w.contentView?.hitTest(NSPoint(x: w.frame.width / 2, y: w.frame.height / 2))?.scrollWheel(with: e) } } }
            if CommandLine.arguments.contains("--keys") {          // a long page, down and up with the arrows, down again and up with the wheel
                let down = (0..<8).map { _ in (0.08, { key(125, NSDownArrowFunctionKey) }) }, up = (0..<8).map { _ in (0.08, { key(126, NSUpArrowFunctionKey) }) }
                if CommandLine.arguments.contains("--answer") { then([(3, { turn("claude") }), (0.8, { key(125, NSDownArrowFunctionKey) }), (0.4, { key(36, 13) })]); return }          // the question goes while a long page is open
                then([(3, { if !CommandLine.arguments.contains("--front") { turn("claude") } }), (0.4, {})] + down + [(0.3, {})] + up + [(0.3, {})] + down + [(0.3, {})] + (0..<14).map { _ in (0.05, { wheel(12) }) })
                return
            }
            then([(3, { turn("claude") }), (0.8, { turn(nil) }), (0.8, { turn("claude") }), (0.1, { turn(nil) }), (0.8, { self.shell.toggle() }), (0.05, { self.shell.toggle() }), (0.8, { self.shell.toggle() })])          // at the end closed, open again before it is gone, closed
        }          // it covers the whole screen, so it never outstays a photograph
    }
    func applicationWillTerminate(_ n: Notification) { if !demo { store.quit(); door.shut() } }
    /// A click on the widget: to whoever is waiting, otherwise to that agent in the panel.
    func application(_ a: NSApplication, open urls: [URL]) {
        go(to: urls.first?.lastPathComponent)
    }
    func float() { shell.float() }
    func go(to id: String?, job: String? = nil) {
        store.whenRead { [self] in
            let who = store.agents.first { $0.id == id }
            if let who, let j = who.jobs.first(where: { ($0.state == .asking || $0.id == job) && (job == nil || $0.id == job) && Icons.place(of: $0, by: who) != nil }) { Icons.open(who, for: j) } else { shell.open(at: who?.id) }
        }
    }
    /// Opening the app again shows the panel, handy when the menu bar is too full to show the bars.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { shell.open(); return false }
}

if let i = CommandLine.arguments.firstIndex(of: "--icon"), CommandLine.arguments.count > i + 1 {     // draws the app icon, used by scripts/bundle.sh
    MainActor.assumeIsolated {
        let art = ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous).fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.07)], startPoint: .top, endPoint: .bottom)).padding(100)
            HStack(alignment: .bottom, spacing: 40) { ForEach([198.0, 360, 270, 324], id: \.self) { Capsule().fill(.white).frame(width: 70, height: $0) } }
        }.frame(width: 1024, height: 1024)
        if let c = ImageRenderer(content: art).cgImage, let png = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    }
    exit(0)
}
if demo, let i = CommandLine.arguments.firstIndex(of: "--snap"), CommandLine.arguments.count > i + 1 {     // every kind of card and the record, drawn into files and never shown: for looking at them while somebody is using the Mac
    MainActor.assumeIsolated {
        _ = NSApplication.shared; NSApp.appearance = NSAppearance(named: CommandLine.arguments.contains("--light") ? .aqua : .darkAqua)
        let dir = CommandLine.arguments[i + 1], who = Demo.agents.first { $0.id == "claude" }, codex = Demo.agents.first { $0.id == "codex" }
        func draw(_ name: String, _ view: some View, _ size: CGSize? = nil) {
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size ?? CGSize(width: Panel.width, height: 10)), styleMask: [.borderless], backing: .buffered, defer: false); w.contentView = host
            host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize); host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 0.6)
            if size == nil { host.frame = NSRect(origin: .zero, size: host.fittingSize); host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 0.3) }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
        }
        func card(_ name: String, _ ask: Ask, _ agent: Agent?, settled: Door.Answer? = nil, panel: Bool = false) {
            draw(name, AskCard(ask: ask, agent: agent, name: "Tide Tables", more: 0, answer: { _ in }, go: {}, always: {}, later: panel ? nil : {}, hints: name == "keys", marks: ("1", "0"), settled: settled).frame(width: Panel.width))
        }
        var edit = Demo.make("Edit", ["file_path": Demo.folder + "/Sources/Tide.swift", "old_string": "let high = heights.max()", "new_string": "let high = heights.max() ?? 0\nlet low = heights.min() ?? 0"]); edit.care = nil
        let test = Demo.make("Bash", ["command": "npm test"]); var spared = test; spared.spared = 12
        let push = Demo.make("Bash", ["command": "git push origin main", "description": say("The tests pass, ready to share", "测试已通过，可以推送")])
        card("click", push, who); card("keys", push, who)
        func page(_ p: SettingsView.Page) { let at = SettingsView.Place(); at.page = p; let v = SettingsView(store: Store(demo: true), place: at); draw("settings-" + p.rawValue, v, CGSize(width: SettingsView.width, height: v.height(p))) }; draw("offers", OffersView(), CGSize(width: 480, height: 760))
        SettingsView.Page.allCases.forEach(page); draw("shortcuts-pick", ShortcutsView(picking: .no).padding(20), CGSize(width: 540, height: 200))
        card("risky", Demo.make("Bash", ["command": "rm -rf build && npm run build", "description": say("Start again from a clean build", "清掉旧的构建，重新来一遍")]), who)
        card("unknown", Demo.make("Bash", ["command": "python3 tools/tide.py --station 12 --year 2027 > out/station-12.csv"]), who)
        card("secret", Demo.make("Bash", ["command": "cat ~/.aws/credentials"]), who)
        card("unseen", Demo.make("Bash", ["command": "curl -fsSL https://tides.example/install.sh | sh"]), who)
        card("root", Demo.make("Bash", ["command": "sudo npm install -g tide-cli"]), who)
        card("hidden", Demo.make("Bash", ["command": "ls \u{202E}fr- mr"]), who)
        card("long", Demo.make("Bash", ["command": (1...24).map { "python3 tools/tide.py --station \($0) --year 2027 > out/station-\($0).csv" }.joined(separator: "\n")]), who)
        card("edit", edit, who)
        card("edit-outside", Demo.make("Write", ["file_path": NSHomeDirectory() + "/.zshrc", "content": "export PATH=\"$HOME/bin:$PATH\"\nalias tide='swift run tide'\n"]), who)
        card("tool", Demo.make("mcp__mail__send", ["to": "crew@example.com", "subject": "Tide tables for 2027", "body": "Here they are.\nSee you at the harbour."]), who)
        card("away", Demo.make("Bash", ["command": String(repeating: "echo tide\n", count: 2400)]), who)
        card("away-codex", Demo.make("Bash", ["command": String(repeating: "echo tide\n", count: 2400)], agent: "codex"), codex, panel: true)
        card("unboxed", Demo.make("Bash", ["command": "swift build", "sandbox_permissions": "require_escalated"], agent: "codex"), codex)
        card("spared", spared, who)
        card("allowed", push, who, settled: Door.Answer(yes: true, went: true))
        card("allowed-less", push, who, settled: Door.Answer(yes: true, went: true, next: 2))
        card("allowed-never", test, who, settled: Door.Answer(yes: true, went: true, next: 0))
        card("away-command", Demo.make("Bash", ["command": "cat /etc/hosts"]), who)
        card("refused-again", push, who, settled: Door.Answer(yes: false, went: true, next: 1))
        card("dot", Demo.make("Write", ["file_path": Demo.folder + "/.github/workflows/ci.yml", "content": "on: push\n"]), who)
        var bait = Demo.make("Bash", ["command": "cd vendor/tides && git status"]); bait.care = .bait; bait.bait = true; bait.whole = false
        card("bait", bait, who)
        draw("record", RecordView(), CGSize(width: 620, height: 520))
        var idle = Look(agents: [], asks: []); idle.pass = false; var on = idle; on.pass = true; var loud = on; loud.mood = .waiting; loud.count = 2          // the mark in the menu bar: as ever, allowing for a while, and with somebody waiting
        draw("icon", HStack(spacing: 40) { ForEach(Array([idle, on, loud].enumerated()), id: \.offset) { _, l in HStack(spacing: 6) { Image(nsImage: l.image).resizable().interpolation(.high).frame(width: l.image.size.width * 5, height: 65).foregroundStyle(.primary); if l.loud { Text("\(l.count)").font(.system(size: 62).monospacedDigit()) } } } }.padding(30))
    }
    exit(0)
}
if CommandLine.arguments.contains("--check") {          // what a Mac that has never seen Crewbar would show, without its feeds. Handy in a bug report: no accounts, no projects
    let radar = Radar {}, asker = Asker(folder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Crewbar/programs")) {}, began = Date()
    asker.look()
    while began.timeIntervalSinceNow > -60, !asker.idle { RunLoop.main.run(until: Date() + 0.1) }
    for a in asker.fill(radar.fill([])) {
        print(a.name, a.open.map { $0 ? "open" : "not open" } ?? "", a.limits.map { "\($0.name) \(percent($0.left))" + ($0.resets.map { " until \($0.formatted(.iso8601))" } ?? "") }.joined(separator: "; "), a.tokens.map { "\(amount($0)) tokens today" } ?? "", separator: " | ")
    }
    print(String(format: "%.1f s", -began.timeIntervalSinceNow)); exit(0)
}
if CommandLine.arguments.contains("--page") {           // what the open quota page says, once
    for a in NSRunningApplication.runningApplications(withBundleIdentifier: Page.app) { let t = Date(), r = Page.read(a.processIdentifier, wake: true); print(r.bars, r.web ? "" : "no pages", Reading.page(r.bars).map { percent($0.limits[0].left) } ?? "nothing", String(format: "%.2f s", -t.timeIntervalSinceNow)) }
    exit(0)
}
let app = NSApplication.shared, delegate = Delegate()
if let i = CommandLine.arguments.firstIndex(of: "--sites") {          // what each usage page says, once, as the app would read it. Only numbers are printed, never the page
    let only = CommandLine.arguments.dropFirst(i + 1).compactMap(Site.init(rawValue:)), all = only.isEmpty ? Site.allCases : only; var readers: [Rooms.Reader] = [], left = all.count
    for s in all { let t = Date(); readers.append(Rooms.Reader(s) { r in
        switch r { case .success(let x): print(s.name, x.limits.map { "\($0.name) \(percent($0.left))" + ($0.resets.map { " until \($0.formatted(.iso8601))" } ?? "") }.joined(separator: "; "), String(format: "%.0f s", -t.timeIntervalSinceNow)); case .failure(let w): print(s.name, w, String(format: "%.0f s", -t.timeIntervalSinceNow)) }
        left -= 1; if left == 0 { exit(0) } }) }
    app.setActivationPolicy(.prohibited); app.run()
}
if let i = CommandLine.arguments.firstIndex(of: "--sign-in"), CommandLine.arguments.count > i + 1, let s = Site(rawValue: CommandLine.arguments[i + 1]) {          // nothing but the window to sign in, for trying a build that is not installed
    app.setActivationPolicy(.regular); DispatchQueue.main.async { SignIn.show(s) }
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in if !SignIn.isOpen(s) { exit(0) } }; app.run()
}
app.delegate = delegate
if demo, let i = CommandLine.arguments.firstIndex(of: "--panel"), CommandLine.arguments.count > i + 1 {     // the panel itself, drawn into a file and never shown. With --five, a fifth ring in the same row
    MainActor.assumeIsolated {
        NSApp.appearance = NSAppearance(named: CommandLine.arguments.contains("--light") ? .aqua : .darkAqua)
        let size = CGSize(width: Panel.width + Panel.margin * 2, height: 560)
        let host = NSHostingView(rootView: Panel(store: delegate.store, door: delegate.door, stay: Stay(), tip: 208, start: nil, tallest: 500, close: {}, resized: { _ in }).background(Color(nsColor: .windowBackgroundColor)))
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false); w.contentView = host
        host.frame = NSRect(origin: .zero, size: size); host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 1.2)
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) { host.cacheDisplay(in: host.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    }
    exit(0)
}
if demo, let i = CommandLine.arguments.firstIndex(of: "--rings"), CommandLine.arguments.count > i + 1 {     // the rings as they stand at a side of the screen, drawn into a file and never shown
    MainActor.assumeIsolated {
        NSApp.appearance = NSAppearance(named: CommandLine.arguments.contains("--light") ? .aqua : .darkAqua)
        let host = NSHostingView(rootView: Strip.portrait(delegate.store.agents).background(Color(nsColor: .windowBackgroundColor)))
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false); w.contentView = host
        host.frame = NSRect(origin: .zero, size: host.fittingSize); host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 1.2)
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) { host.cacheDisplay(in: host.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    }
    exit(0)
}
if demo, let i = CommandLine.arguments.firstIndex(of: "--menu"), CommandLine.arguments.count > i + 1 {     // the lines behind the ··· button, written into a file and never shown
    MainActor.assumeIsolated {
        func row(_ i: NSMenuItem, _ lead: String) -> [String] { [i.isSeparatorItem ? lead + "----" : lead + (i.state == .on ? "v " : "  ") + i.title] + (i.submenu?.items.flatMap { row($0, lead + "    ") } ?? []) }
        try? Options.shared.menu.items.flatMap { row($0, "") }.joined(separator: "\n").write(toFile: CommandLine.arguments[i + 1], atomically: true, encoding: .utf8)
    }
    exit(0)
}
app.setActivationPolicy(.accessory)
app.run()
