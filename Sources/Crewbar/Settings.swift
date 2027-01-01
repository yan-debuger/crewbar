import Combine
import CrewbarCore
import SwiftUI

/// Everything that is set once and then left alone. The menu keeps what changes from hour to hour, and what is looked up has a window of its own.
struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case general, usage, approvals
        var id: Self { self }
        var name: String { switch self { case .general: say("General", "通用"); case .usage: say("Usage", "额度"); case .approvals: say("Approvals", "批准") } }
        var icon: String { switch self { case .general: "gearshape"; case .usage: "gauge.with.dots.needle.50percent"; case .approvals: "hand.raised" } }
    }
    final class Place: ObservableObject { @Published var page = Page.general }
    static let width: CGFloat = 540
    let store: Store
    @ObservedObject var place: Place
    var body: some View {
        VStack(spacing: 0) {
            Choice(all: Page.allCases, name: \.name, icon: \.icon, at: $place.page).frame(height: Kit.strip)
            ScrollView { content(place.page) }.scrollBounceBehavior(.basedOnSize).id(place.page)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Pane()).ignoresSafeArea()
    }
    private func content(_ p: Page) -> some View {
        Group {
            switch p {
            case .general: General(store: store)
            case .usage: UsageView(store: store)
            case .approvals: Approvals(store: store)
            }
        }
        .padding(.horizontal, Kit.edge).padding(.top, 16).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .topLeading)
    }
    /// How tall this page is with nothing cut off.
    func height(_ p: Page) -> CGFloat { Kit.strip + NSHostingController(rootView: content(p).frame(width: Self.width).fixedSize(horizontal: false, vertical: true)).sizeThatFits(in: CGSize(width: Self.width, height: 10_000)).height }

    private struct Switcher: View {
        let title: String, sub: String?; let on: Binding<Bool>
        init(_ title: String, _ sub: String? = nil, _ on: Binding<Bool>) { (self.title, self.sub, self.on) = (title, sub, on) }
        var body: some View { Row(title, sub) { Toggle(title, isOn: on).toggleStyle(.switch).labelsHidden().controlSize(.small).tint(.green) } }
    }
    private struct General: View {
        @ObservedObject var store: Store
        @ObservedObject private var login = Login.shared
        var body: some View {
            Block {
                Switcher(say("Open at Login", "登录时打开"), nil, Binding(get: { login.on }, set: { _ in login.toggle(before: {}) }))
                Switcher(say("Show Rings at the Screen Edge", "在屏幕侧边显示圆环"), say("They tuck themselves away until the pointer comes near. Drag them anywhere.", "平时收起来，指针靠近才出来，可以拖到任何位置。"), Binding(get: { Strip.on }, set: { Strip.on = $0; delegate.float(); store.objectWillChange.send() }))
                Row(say("Notifications", "通知")) { if store.refused { Button(say("Open Settings…", "打开通知设置…")) { Options.shared.settings() }.buttonStyle(Pill()) } else { Text(say("On", "已打开")).font(.system(size: 13)).foregroundStyle(.secondary) } }
            }
            .onAppear { login.refresh(); store.notes?.look() }
        }
    }
    private struct Approvals: View {
        @ObservedObject var store: Store
        var body: some View {
            let here = Switch.allCases.filter { demo || $0.here }
            VStack(alignment: .leading, spacing: 26) {
                Block(title: say("Approve from the Menu Bar", "在菜单栏批准请求")) {
                    if here.isEmpty { Foot(say("Claude Code and Codex turn up here once they are on this Mac.", "这台 Mac 上装了 Claude Code 或 Codex，就会出现在这里。")) }
                    ForEach(here, id: \.self) { s in          // it asks before it adds anything, so the switch follows what was answered
                        Switcher(s.name, s == .codex && s.part && !s.trusted ? say("Codex still has to trust Crewbar.", "还需要在 Codex 里信任 Crewbar。") : nil, Binding(get: { s.part }, set: { _ in s.ask() }))
                    }
                    if here.contains(.codex), Switch.codex.part, !Switch.codex.trusted { Row(say("One step left", "还差一步")) { Button(say("Trust Crewbar in Codex…", "在 Codex 中信任 Crewbar…")) { Join.go(.trust) }.buttonStyle(Pill()) } }
                    Switcher(say("Ask Less Often", "常允许的操作逐渐少问"), say("What you keep allowing is asked less and less. Anything with an orange button is always asked.", "同一类操作一直允许，就慢慢少问。按钮是橙色的，每次都问。"), Binding(get: { Habits.on }, set: { Habits.on = $0; store.objectWillChange.send() }))
                }
                ShortcutsView()
            }
        }
    }
}

/// The windows that are asked for from the menu. One of each, brought back when asked for again.
enum Settings {
    private static var windows: [String: NSWindow] = [:], turn: AnyCancellable?
    private static let place = SettingsView.Place()
    private static func window(_ key: String, _ style: NSWindow.StyleMask, _ title: String, _ size: NSSize, _ view: () -> some View) -> NSWindow {
        if let w = windows[key] { return w }
        let w = Plain(contentRect: NSRect(origin: .zero, size: size), styleMask: style.union([.titled, .closable, .fullSizeContentView]), backing: .buffered, defer: false)
        let h = NSHostingController(rootView: view().transformEnvironment(\.controlActiveState) { if behind { $0 = .key } }); h.sizingOptions = []
        w.isReleasedWhenClosed = false; w.collectionBehavior.insert(.moveToActiveSpace); w.contentViewController = h; w.title = title
        w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.titlebarSeparatorStyle = .none; w.isMovableByWindowBackground = true          // the glass goes up to the top edge, and the name is in the page where it needs one
        let bar = NSToolbar(identifier: "room"); w.toolbar = bar; w.toolbarStyle = .unified          // empty: it puts the three buttons in the middle of a taller top
        w.setContentSize(size); w.center(); windows[key] = w; return w
    }
    private static let behind = demo && CommandLine.arguments.contains("--behind")          // for a picture while somebody is using the Mac
    private static func bring(_ w: NSWindow) { if behind { w.orderBack(nil) } else { NSApp.activate(); w.makeKeyAndOrderFront(nil) } }

    static func show(_ page: SettingsView.Page? = nil) {
        if let page { place.page = page }
        let fresh = windows["settings"] == nil, view = SettingsView(store: delegate.store, place: place)
        let w = window("settings", [], "", NSSize(width: SettingsView.width, height: 400)) { view }
        func fit(_ p: SettingsView.Page) {          // as tall as the page that is showing, growing downward
            let room = (w.screen ?? NSScreen.main)?.visibleFrame ?? w.frame, h = min(view.height(p), room.height), top = max(w.frame.maxY, room.minY + h)
            w.title = p.name; w.setFrame(NSRect(x: w.frame.minX, y: top - h, width: SettingsView.width, height: h), display: true, animate: w.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
        if fresh { turn = place.$page.dropFirst().removeDuplicates().receive(on: RunLoop.main).sink { fit($0) } }          // after the page has changed: resizing in the middle of it left the old one standing
        if !w.isVisible { fit(place.page); if fresh { w.center() } }
        bring(w)
    }
    /// What was allowed and denied. Something to look things up in, so it can be made larger.
    static func record() {
        let w = window("record", [.resizable, .miniaturizable], say("Activity", "活动记录"), NSSize(width: 660, height: 540)) { RecordView().background(Pane()).ignoresSafeArea() }
        w.contentMinSize = NSSize(width: 580, height: 340); bring(w)
    }
    /// Where tokens are given away.
    static func offers() {
        let all = NSHostingController(rootView: OffersView().frame(width: 480)).sizeThatFits(in: CGSize(width: 480, height: 10_000)).height
        bring(window("offers", [], "Token Hunter", NSSize(width: 480, height: min(all, (NSScreen.main?.visibleFrame.height ?? 800) - 20))) { ScrollView { OffersView() }.scrollBounceBehavior(.basedOnSize).background(Pane()).ignoresSafeArea() })
    }
}
