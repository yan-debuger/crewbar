import AppKit
import ApplicationServices
import SwiftUI
import CrewbarCore

/// Doubao Work has no command that says what is left, only a page of its own. While that page is open in the app, wherever the window lies, the bars on it are read, the way VoiceOver would.
/// Nothing else is: of everything on the way there only its kind is asked for, never its words. Off until you turn it on, and macOS asks you too.
final class Page {
    static let id = "doubao", app = "com.work.pc.doubao"
    private static let host = "www.doubao.com", path = "/member/quota-management"
    private let keep = UserDefaults.standard, queue = DispatchQueue(label: "crewbar.page", qos: .utility), changed: () -> Void
    private var clock: Timer?, asked = Date.distantPast, busy = false, there = false, woken: pid_t = 0          // there: the page was open the last time we looked
    init(changed: @escaping () -> Void) {
        self.changed = changed
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.app { self?.look() }
        }
        run()
    }

    private(set) var on: Bool { get { keep.bool(forKey: "page") } set { keep.set(newValue, forKey: "page") } }
    /// macOS lets us. It can be taken back at any time in System Settings.
    static var allowed: Bool { AXIsProcessTrusted() }
    private var said: Reading? {
        get { guard on, let v = keep.array(forKey: "pageSaid") as? [Double], v.count == 2 else { return nil }; return Reading.page(left: v[0], at: Date(timeIntervalSince1970: v[1])) }
        set { if let r = newValue, let l = r.limits.first { keep.set([l.left, r.at.timeIntervalSince1970], forKey: "pageSaid") } else { keep.removeObject(forKey: "pageSaid") } }
    }
    func fill(_ agents: [Agent]) -> [Agent] {
        guard let i = agents.firstIndex(where: { $0.id == Self.id }) else { return agents }
        var all = agents
        guard on else { all[i].hint = keep.bool(forKey: "pageAsked") ? say("Right-click to read its quota page", "右键点它，可读取用量页") : say("Click to read its quota page", "点一下，可读取它的用量页"); return all }
        all[i].hint = Self.allowed ? say("Open its quota page to read it", "打开它的用量页就能读到") : say("Needs Accessibility access", "需要“辅助功能”权限")
        guard Self.allowed, let said, (all[i].read ?? .distantPast) <= said.at else { return all }
        all[i].limits = said.limits; all[i].left = said.limits[0].left; all[i].resets = nil; all[i].read = said.at; all[i].found = false
        return all
    }

    // MARK: the switch

    /// It lives on Doubao Work's own icon: nobody else has a page like this, so the menu for everybody is no place for it.
    @MainActor @ViewBuilder static func menu(_ a: Agent, before close: @escaping () -> Void) -> some View {
        if a.id == id {
            let page = delegate.store.page
            Divider()
            Toggle(page.on ? say("Read Its Quota Page", "读取它的用量页") : say("Read Its Quota Page…", "读取它的用量页…"), isOn: Binding(get: { page.on }, set: { _ in if !page.on { close() }; page.ask() }))          // turning it off asks nothing, so the panel stays
            if page.on, !allowed { Button(say("Allow Accessibility…", "打开“辅助功能”权限…")) { close(); page.settings() } }
        }
    }

    /// The first click on its icon asks, once: that is where somebody would look for it. After that the question waits in the right-click menu.
    func offer() { if !on, !demo, !keep.bool(forKey: "pageAsked") { ask() } }
    func ask() {
        keep.set(true, forKey: "pageAsked")
        if on { on = false; said = nil; there = false; run(); changed(); return }
        let a = NSAlert(); a.messageText = say("Read what is left in Doubao Work?", "要读取豆包工作的剩余额度吗？")
        a.informativeText = say("Whenever its quota page is open in the app, Crewbar reads the usage bars there, and nothing else. You need not sign in again.\n\nmacOS will ask you to allow Accessibility. That would let an app read any window; Crewbar only ever looks at Doubao Work.",
                                "豆包工作停在用量页时，Crewbar 会读上面的用量条，别的内容不读，也不用再登录一次。\n\n系统会请你打开“辅助功能”权限。有这个权限的 App 能读到任何窗口，Crewbar 只看豆包工作这一个。")
        a.addButton(withTitle: say("Turn On", "打开")); a.addButton(withTitle: say("Not Now", "以后")); NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn else { changed(); return }          // the line under its icon now says where the question went
        on = true; run(); changed()
        if !Self.allowed { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        look()
    }
    func settings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }

    // MARK: looking

    private func run() {
        clock?.invalidate(); clock = nil; guard on, !demo else { return }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.look(age: NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.app ? 5 : 60) }          // you are there, or you may be
        t.tolerance = 2; RunLoop.main.add(t, forMode: .common); clock = t
    }
    private var could: Bool?
    /// Main thread only. The looking itself happens beside it.
    func look(age: TimeInterval = 0) {
        guard on, !busy, -asked.timeIntervalSinceNow >= age - 1 else { return }
        let can = Self.allowed; if can != could { could = can; changed() }
        guard can, let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.app).first else { there = false; return }
        asked = Date(); busy = true; let pid = app.processIdentifier, wake = woken != pid, front = app.isActive
        queue.async { [weak self] in
            let (bars, web) = Self.read(pid, wake: wake)
            DispatchQueue.main.async { self?.took(bars, web ? pid : 0, front) }
        }
    }
    private func took(_ bars: [String], _ pid: pid_t, _ front: Bool) {
        busy = false; if pid != 0 { woken = pid }; guard on else { return }
        guard let r = Reading.page(bars) else { there = false; return }
        // A page left open behind other windows does not follow what is spent, so its number keeps the age it had when you last saw it.
        if !there || front || r.limits[0].left != said?.limits[0].left { said = r; changed() }
        there = true
    }
    /// The labels of the bars on the quota page. `web`: the app shows what is on its pages at all, which it does only once somebody has asked.
    static func read(_ pid: pid_t, wake: Bool) -> (bars: [String], web: Bool) {
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 1)
        func get(_ x: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(x, k as CFString, &v) == .success ? v : nil }
        func look() -> ([String], Bool) {
            var bars: [String] = [], web = false, n = 0; let end = Date() + 2
            func walk(_ x: AXUIElement, _ deep: Int, _ page: Bool) {
                guard n < 6000, deep < 80, Date() < end else { return }; n += 1
                var page = page
                switch get(x, "AXRole") as? String {
                case "AXWebArea": web = true; let u = get(x, "AXURL"); if let u = u as? URL ?? (u as? String).flatMap(URL.init(string:)) { page = u.host == host && u.path == path }
                case "AXProgressIndicator": if page, let t = get(x, "AXDescription") as? String { bars.append(t) }; return
                case "AXStaticText", "AXImage", "AXTextArea", "AXTextField", "AXButton", "AXLink", "AXMenuBar", nil: return          // nothing we want lies inside these
                default: break
                }
                for c in get(x, "AXChildren") as? [AXUIElement] ?? [] { walk(c, deep + 1, page) }
            }
            for w in get(app, "AXWindows") as? [AXUIElement] ?? [] { walk(w, 0, false) }
            return (bars, web)
        }
        let first = look(); guard wake, !first.1 else { return first }
        let key = "AXEnhancedUserInterface" as CFString, was = get(app, key as String) as? Bool ?? false          // what VoiceOver sets, and we put it back
        AXUIElementSetAttributeValue(app, key, kCFBooleanTrue); defer { if !was { AXUIElementSetAttributeValue(app, key, kCFBooleanFalse) } }
        for _ in 0..<8 { usleep(500_000); let r = look(); if !r.0.isEmpty { return r } }
        return look()
    }
}
