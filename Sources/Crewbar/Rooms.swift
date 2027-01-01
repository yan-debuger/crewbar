import CrewbarCore
import SwiftUI
import WebKit

/// For agents that show what is left only on their website. You sign in there yourself, in a window on the company's own page, and from then on Crewbar opens
/// that one page now and then and reads the numbers on it. What the site remembers of you stays in a room of its own on this Mac: never copied, never looked into, and gone when you take it out.
final class Rooms: NSObject, ObservableObject {
    enum State: Equatable { case none, asking, left(Double), out, unread, silent }          // out: signed out again. unread: signed in, but no number we can be sure of
    static let shared = Rooms()
    @Published private(set) var states: [Site: State] = [:]
    var changed: () -> Void = {}
    private var said: [Site: Reading] = [:], readers: [Site: Reader] = [:], asked = Date.distantPast
    func on(_ s: Site) -> Bool { !demo && UserDefaults.standard.bool(forKey: "site." + s.rawValue) }

    func start() { if !demo { for s in Site.allCases where on(s) { states[s] = .asking }; look(age: 0) } }
    /// Half an hour, or ten minutes while somebody looks. One after the other: a page takes some memory while it is open.
    func look(age: TimeInterval = 1800) {
        guard !demo, readers.isEmpty, -asked.timeIntervalSinceNow >= age else { return }
        let todo = Site.allCases.filter(on); guard !todo.isEmpty else { return }
        asked = Date(); next(todo)
    }
    private func next(_ todo: [Site]) {
        guard let s = todo.first else { return }
        guard on(s), readers[s] == nil else { return next(Array(todo.dropFirst())) }
        readers[s] = Reader(s) { [weak self] r in
            guard let self else { return }; readers[s] = nil
            if on(s) { take(s, r) }
            next(Array(todo.dropFirst()))
        }
    }
    private func take(_ s: Site, _ r: Result<Reading, Reader.Why>) {
        switch r {
        case .success(let x): said[s] = x; states[s] = .left(x.limits.map(\.left).min() ?? 0)
        case .failure(.out): said[s] = nil; states[s] = .out
        case .failure(.unread): states[s] = .unread          // the last number keeps its age until it is too old to show
        case .failure(.silent): if said[s] == nil { states[s] = .silent }
        }
        changed()
    }
    /// The number was on the page in the window, so this is where it comes from now on.
    func keep(_ s: Site, _ r: Reading?) {
        UserDefaults.standard.set(true, forKey: "site." + s.rawValue)
        if let r { take(s, .success(r)) } else { states[s] = .unread }
    }
    func remove(_ s: Site) {
        UserDefaults.standard.removeObject(forKey: "site." + s.rawValue); readers[s]?.stop(); readers[s] = nil; said[s] = nil; states[s] = nil; SignIn.close(s); changed()
        WKWebsiteDataStore(forIdentifier: s.room).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if !self.on(s), !SignIn.isOpen(s) { WKWebsiteDataStore.remove(forIdentifier: s.room) { _ in } } }          // the empty room too, once nobody is in it
        }
    }
    func fill(_ all: [Agent]) -> [Agent] {
        var out = Site.fill(all, with: said)
        for i in out.indices where out[i].left == nil && out[i].hint == nil { if let s = Site(rawValue: out[i].id) { out[i].hint = on(s) ? states[s] == .out ? say("Sign in again in Settings", "登录过期了，在设置里重新登录") : nil : say("Sign in under Settings › Usage", "在“设置 › 额度”里登录就能看") } }
        return out
    }
    @ViewBuilder static func menu(_ a: Agent, before close: @escaping () -> Void) -> some View {
        if let s = Site(rawValue: a.id), !shared.on(s) { Divider(); Button(say("Sign In to See What’s Left…", "登录查看额度…")) { close(); if !demo { SignIn.show(s) } } }
    }

    static func view(_ s: Site, _ frame: NSRect) -> WKWebView {
        let c = WKWebViewConfiguration(); c.websiteDataStore = WKWebsiteDataStore(forIdentifier: s.room); c.mediaTypesRequiringUserActionForPlayback = .all
        c.applicationNameForUserAgent = "Version/18.2 Safari/605.1.15"          // the engine is Safari's. Without its name some sites send a page for no browser at all
        return WKWebView(frame: frame, configuration: c)
    }
    /// The words on the page, and only on the right one.
    static func read(_ v: WKWebView, _ s: Site, then: @escaping (Reading?) -> Void) {
        guard s.here(v.url) else { return then(nil) }
        v.evaluateJavaScript("document.body ? document.body.innerText.slice(0, 200000) : ''") { t, _ in
            guard s.here(v.url), let t = t as? String else { return then(nil) }
            then(s.read(t))
        }
    }
    /// https only, and no links into other apps.
    static func fine(_ url: URL?) -> Bool { ["https", "about", "blob", "data"].contains(url?.scheme?.lowercased() ?? "") }

    /// Opens the page where nobody sees it, waits until the number stands still, and closes it again.
    final class Reader: NSObject, WKNavigationDelegate {
        enum Why: Error { case out, unread, silent }
        private let site: Site, view: WKWebView, done: (Result<Reading, Why>) -> Void
        private var clock: Timer?, last: [Limit]?, ticks = 0, failed = false
        init(_ s: Site, done: @escaping (Result<Reading, Why>) -> Void) {
            (site, view, self.done) = (s, Rooms.view(s, NSRect(x: 0, y: 0, width: 1100, height: 900)), done); super.init()
            view.navigationDelegate = self; view.load(URLRequest(url: s.page, timeoutInterval: 20))
            clock = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.tick() }
        }
        func stop() { clock?.invalidate(); clock = nil; view.stopLoading(); view.navigationDelegate = nil }
        private func end(_ r: Result<Reading, Why>) { guard clock != nil else { return }; stop(); done(r) }
        private func tick() {
            ticks += 1
            if ticks > 16 || failed { return end(.failure(failed || view.url == nil || view.isLoading && !site.here(view.url) ? .silent : site.here(view.url) ? .unread : .out)) }
            if ticks > 4, !view.isLoading, site.door(view.url) { return end(.failure(.out)) }
            if ticks > 6, !view.isLoading, last == nil { view.evaluateJavaScript("document.body ? document.body.innerText.slice(0, 200000) : ''") { [weak self] t, _ in if Site.asks(t as? String ?? "") { self?.end(.failure(.out)) } } }
            Rooms.read(view, site) { [weak self] r in
                guard let self, let r else { return }
                if last == r.limits { end(.success(r)) } else { last = r.limits }          // pages count up from nought while they load
            }
        }
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { decisionHandler(Rooms.fine(a.request.url) ? .allow : .cancel) }
        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { if (e as NSError).code != NSURLErrorCancelled, (e as NSError).domain == NSURLErrorDomain { failed = true } }
    }
}

/// The window to sign in. It shows the company's own page and its real address. Crewbar fills in nothing and never reads what you type.
final class SignIn: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private static var open: [Site: SignIn] = [:]
    static func isOpen(_ s: Site) -> Bool { open[s] != nil }
    static func close(_ s: Site) { open[s]?.window.close() }
    static func show(_ s: Site) { let w = open[s] ?? SignIn(s); open[s] = w; NSApp.activate(); w.window.makeKeyAndOrderFront(nil) }

    let site: Site, view: WKWebView, window: NSWindow
    @Published private(set) var host = ""
    @Published private(set) var line = ""
    @Published private(set) var here = false
    @Published private(set) var got = false
    private var extras: [NSWindow] = [], clock: Timer?, left = false, last: [Limit]?, watch: NSKeyValueObservation?
    private init(_ s: Site) {
        site = s; view = Rooms.view(s, NSRect(x: 0, y: 0, width: 900, height: 640))
        window = Plain(contentRect: NSRect(x: 0, y: 0, width: 900, height: 720), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = say("Sign In to \(s.name)", "登录 \(s.name)"); window.isReleasedWhenClosed = false; window.collectionBehavior.insert(.moveToActiveSpace); window.delegate = self
        window.contentViewController = NSHostingController(rootView: Face(it: self)); window.setContentSize(NSSize(width: 900, height: 720)); window.center()
        view.navigationDelegate = self; view.uiDelegate = self
        watch = view.observe(\.url, options: [.initial, .new]) { [weak self] _, _ in DispatchQueue.main.async { self?.moved() } }
        view.load(URLRequest(url: s.page))
        clock = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.look() }
    }
    private func moved() { host = view.url?.host ?? ""; here = site.here(view.url); if !got { line = say("Sign in on the page above. Crewbar reads the numbers as soon as they show.", "在上面的页面里登录。看到用量以后，Crewbar 会自己读出来。") } }
    private func look() {
        guard !got else { return }
        Rooms.read(view, site) { [weak self] r in
            guard let self, !got, let r else { return }
            guard last == r.limits else { last = r.limits; return }
            got = true; Rooms.shared.keep(site, r)
            line = say("Found it: \(Int(((r.limits.map(\.left).min() ?? 0) * 100).rounded()))% left. You can close this window.", "读到了，还剩 \(Int(((r.limits.map(\.left).min() ?? 0) * 100).rounded()))%。可以关掉这个窗口了。")
        }
    }
    func go() { view.load(URLRequest(url: site.page)) }
    /// Signed in, but the page says it in a way we don't know. It is kept, in case the next look goes better.
    func finish() { if !got { Rooms.shared.keep(site, nil) }; window.close() }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        guard w === view else { return }
        if site.door(w.url) { left = true } else if left, !site.here(w.url) { left = false; go() }          // most sites drop you on their front page afterwards
    }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { decisionHandler(Rooms.fine(a.request.url) ? .allow : .cancel) }
    /// Signing in with somebody else's account often happens in a small window of its own. It has to be a real one, or nothing happens at all.
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        guard extras.count < 4, a.request.url == nil || a.request.url?.absoluteString == "" || Rooms.fine(a.request.url) else { return nil }
        let size = NSSize(width: min(max(f.width?.doubleValue ?? 520, 380), 1000), height: min(max(f.height?.doubleValue ?? 640, 380), 800))
        let v = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: c); v.navigationDelegate = self; v.uiDelegate = self
        let p = Plain(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false; p.contentView = v; p.title = a.request.url?.host ?? window.title; p.delegate = self; p.center(); p.makeKeyAndOrderFront(nil); extras.append(p); return v
    }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { if w !== view { w.window?.title = w.url?.host ?? "" } }          // whose page it is, always in sight
    func webViewDidClose(_ w: WKWebView) { w === view ? window.close() : w.window?.close() }
    func windowWillClose(_ n: Notification) {
        guard let w = n.object as? NSWindow else { return }
        if w !== window { extras.removeAll { $0 === w }; return }
        clock?.invalidate(); watch = nil; view.stopLoading(); view.navigationDelegate = nil; view.uiDelegate = nil; extras.forEach { $0.close() }
        DispatchQueue.main.async { [site] in Self.open[site] = nil }
    }

    private struct Web: NSViewRepresentable { let v: WKWebView; func makeNSView(context: Context) -> WKWebView { v }; func updateNSView(_ v: WKWebView, context: Context) {} }
    private struct Face: View {
        @ObservedObject var it: SignIn
        var body: some View {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(it.host).font(.system(size: 12)).textSelection(.enabled); Spacer()
                    if !it.here { Button(say("Usage Page", "回到用量页")) { it.go() }.controlSize(.small) }
                }.padding(.horizontal, 14).padding(.vertical, 8)
                Divider(); Web(v: it.view); Divider()
                HStack(spacing: 10) {
                    if it.got { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true) }
                    Text(it.line).font(.system(size: 12)).foregroundStyle(it.got ? .primary : .secondary).fixedSize(horizontal: false, vertical: true); Spacer()
                    Button(say("Done", "完成")) { it.got || it.here ? it.finish() : it.window.close() }.keyboardShortcut(it.got ? .defaultAction : nil)
                }.padding(.horizontal, 14).padding(.vertical, 10)
            }.frame(minWidth: 640, minHeight: 480)
        }
    }
}

/// Every agent on this Mac and where its number comes from: by itself, or after you sign in.
struct UsageView: View {
    @ObservedObject var store: Store
    @ObservedObject private var rooms = Rooms.shared
    var body: some View {
        let all = store.agents.filter { !$0.loose }, now = Date()
        let mute = all.filter { Site(rawValue: $0.id) == nil && !Tool.telling.contains($0.id) && $0.share(at: now) == nil }.map(\.name)          // nothing to read and nothing to click: small print, not rows
        let shut = all.filter { a in Site(rawValue: a.id).map { !rooms.on($0) } == true && a.share(at: now) == nil }          // would tell, once signed in
        let told = all.filter { a in !mute.contains(a.name) && !shut.contains { $0.id == a.id } }
        VStack(alignment: .leading, spacing: 24) {
            if !told.isEmpty { Block(title: say("What’s Left", "还剩多少"), inset: 48) { ForEach(told) { row($0, now) } } }
            if !shut.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Heading(say("Sign In to See", "登录后就能看到"))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: max(3, min(4, shut.count))), spacing: 10) { ForEach(shut) { a in door(a, now) } }
                    Foot(say("You sign in on the company’s own page, and Crewbar never reads your password. The sign-in stays on this Mac until you remove it here.", "在它们自己的网页上登录，Crewbar 不读你的密码。登录状态只留在这台 Mac 上，随时能移除。"))
                }
            }
            BalancesView()
            VStack(alignment: .leading, spacing: 10) {
                Row(say("Running low?", "额度不够用？"), say("Token Hunter knows who gives some away.", "Token Hunter 里有哪几家在免费送。")) { Button("Token Hunter…") { Settings.offers() }.buttonStyle(Pill()) }
                if !mute.isEmpty { let n = mute.joined(separator: say(", ", "、")); Foot(say("There is no way yet to ask what \(n) has left.", "\(n)还没有能查额度的办法。")) }
            }
        }
    }
    private func row(_ a: Agent, _ now: Date) -> some View {
        let site = Site(rawValue: a.id), on = site.map(rooms.on) ?? false, st = site.flatMap { rooms.states[$0] } ?? .none, part = a.share(at: now)
        let tight = a.tightest, resets = tight?.resets ?? a.resets
        let wrong = on && st == .unread ? say("Signed in, but no number it can be sure of.", "登录了，但页面上没认出额度。") : on && st == .silent ? say("The page didn’t open. Crewbar will try again.", "页面没打开，过会儿再试。") : on && st == .out ? say("Signed out. Sign in once more.", "登录过期了，要再登一次。") : nil
        let calm = part == nil ? say("No answer yet", "还没读到") : [tight?.name, resets.flatMap { $0 > now ? say("resets \(when($0))", "\(when($0)) 重置") : nil }].compactMap { $0 }.joined(separator: say(", ", "，"))
        return Row(a.name, wrong ?? (calm.isEmpty ? nil : calm), warm: wrong != nil) { Ring(agent: a, now: now, side: 36, line: 3, icon: 18) } tail: {
            HStack(spacing: 8) {
                if let site, on, st == .out || st == .unread { Button(st == .out ? say("Sign In…", "登录…") : say("Open Page…", "打开页面…")) { if !demo { SignIn.show(site) } }.buttonStyle(Pill()).accessibilityLabel(say("Sign in to \(a.name)", "登录 \(a.name)")) }
                if let part { Text(part).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(a.isLow(at: now) ? AnyShapeStyle(.red) : AnyShapeStyle(a.isStale(at: now) ? .secondary : .primary)) }
                else if on, st == .asking { ProgressView().controlSize(.small) }
                if let site, on { Minus(say("Sign out of \(a.name) and delete the sign-in", "退出 \(a.name) 并删掉登录")) { rooms.remove(site) } }
            }
        }
    }
    private func door(_ a: Agent, _ now: Date) -> some View {
        VStack(spacing: 8) {
            if let i = Icons.of(a) { Face(icon: i, side: 30).accessibilityHidden(true) }
            Text(a.name).font(.system(size: 13)).lineLimit(1)
            Button(say("Sign In…", "登录…")) { if !demo, let s = Site(rawValue: a.id) { SignIn.show(s) } }.buttonStyle(Pill()).accessibilityLabel(say("Sign in to \(a.name)", "登录 \(a.name)"))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 13).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Wash(0.05, light: 0.035)))
    }
}
