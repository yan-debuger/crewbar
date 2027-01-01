import AppKit
import Combine
import CrewbarCore
import SwiftUI

/// The rings on their own, one above the other, wherever you put them. At a side of the screen they slip away and leave a thin handle: touch that side and they are back.
/// A panel let go at a side leaves them there; pulled back up under the icon, they go back into it.
final class Strip {
    static var on: Bool { get { demo ? shown : UserDefaults.standard.bool(forKey: "strip") } set { if demo { shown = newValue } else { UserDefaults.standard.set(newValue, forKey: "strip") } } }
    private static var shown = CommandLine.arguments.contains("--strip")
    private static var screen = demo ? 0 : UserDefaults.standard.integer(forKey: "berth.screen") { didSet { if !demo { UserDefaults.standard.set(screen, forKey: "berth.screen") } } }
    private static var tried = CommandLine.arguments.contains("--left") ? Berth(side: .left, x: 0, y: 0.5) : Berth.first          // made up, it is kept for as long as it runs
    private static var berth: Berth {
        get { demo ? tried : UserDefaults.standard.data(forKey: "berth").flatMap { try? JSONDecoder().decode(Berth.self, from: $0) } ?? .first }
        set { if demo { tried = newValue } else { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "berth") } }
    }
    /// None at all for a moment, while a display goes to sleep.
    private static var home: NSScreen? { NSScreen.screens.first { Int($0.displayID) == screen } ?? NSScreen.main ?? NSScreen.screens.first }

    /// Who has a ring.
    private static func crew(_ all: [Agent]) -> [Agent] { Agent.inOrder(all).filter { !$0.loose && !$0.isMute() } }
    static var round: CGFloat { StripView.corner }
    /// Where the rings would lie if a panel were let go now: nowhere, unless the hand is at a side.
    static func slot(for panel: NSRect, of all: [Agent], on screen: NSScreen) -> NSRect? {
        let n = crew(all).count
        return n == 0 ? nil : Berth.folded(panel, hand: NSEvent.mouseLocation.x, to: CGSize(width: StripView.width, height: StripView.height(n)), in: screen.visibleFrame)
    }
    /// There from now on.
    static func dock(_ pill: NSRect, on s: NSScreen) { screen = Int(s.displayID); berth = Berth(pill, in: s.visibleFrame); on = true }
    /// As they look, for a picture.
    static func portrait(_ all: [Agent]) -> some View { let f = Rings(); f.agents = crew(all); f.mood = Agent.mood(all).0; return StripView(face: f) }

    private let go: (String, NSRect, CGFloat) -> Void, leave: () -> Void
    private let nest: () -> (rect: NSRect, screen: NSScreen)?, back: () -> Void          // the panel as it hangs under the icon, and going back into it
    private let face = Rings(), window: StripWindow, moor = Mooring()
    private var at = Strip.berth, hold: Set<AnyCancellable> = [], turn: DispatchWorkItem?, over = false, asked = false, lids: [String: NSRect] = [:]          // asked: its menu is up. lids: what lies on the screen right now, the panel and a card
    private static let touch: CGFloat = 3                                 // of the very edge of the screen
    /// The ring whose details are open: stay until they are closed.
    var open: String? { didSet { if open != oldValue { face.open = open; rest(after: open == nil ? 0.6 : 0) } } }

    init(store: Store, door: Door, go: @escaping (String, NSRect, CGFloat) -> Void, leave: @escaping () -> Void, nest: @escaping () -> (rect: NSRect, screen: NSScreen)?, back: @escaping () -> Void) {
        (self.go, self.leave, self.nest, self.back) = (go, leave, nest, back)
        window = StripWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .floating; window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false; window.isReleasedWhenClosed = false; window.animationBehavior = .none; window.allowsToolTipsWhenApplicationIsInactive = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]          // not over a full-screen app: that is for one thing only
        window.contentView = NSHostingView(rootView: StripView(face: face)); window.owner = self; face.press = { [weak self] in self?.tap($0) }
        store.$agents.combineLatest(door.$asks).receive(on: DispatchQueue.main).sink { [weak self] in self?.show($0, $1) }.store(in: &hold)          // some only ask here, and say nothing in their own files
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in self?.settle() }.store(in: &hold)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification).delay(for: 1, scheduler: DispatchQueue.main).sink { [weak self] _ in self?.settle() }.store(in: &hold)          // a screen may have gone meanwhile
        show(store.agents, door.asks)          // there at once: a card that comes up in the same breath asks where they live
    }
    func close() { turn?.cancel(); moor.clear(); hold = []; window.contentView = nil; window.close() }

    private func show(_ all: [Agent], _ asks: [Ask]) {
        let crew = Self.crew(all), resized = crew.count != face.agents.count
        let asked = Set(asks.map(\.agent)), mood = Look(agents: all, asks: asks).mood
        if crew != face.agents { face.agents = crew }; if asked != face.asked { face.asked = asked }; if mood != face.mood { face.mood = mood }
        guard resized else { return }
        settle(); if crew.isEmpty { window.orderOut(nil) } else { window.orderFrontRegardless(); rest(after: 2) }
    }

    // MARK: Where it is

    private var size: CGSize { CGSize(width: StripView.width, height: StripView.height(face.agents.count)) }
    private var pill: NSRect { window.frame.insetBy(dx: StripView.margin, dy: StripView.margin) }
    private var canHide: Bool { at.side.flatMap { s in Self.home.map { h in Berth.ends(s, of: h.frame, room: h.visibleFrame, others: NSScreen.screens.filter { $0 != h }.map(\.frame)) } } ?? false }
    private func settle(gently: Bool = false) {
        guard !window.dragging, let home = Self.home else { return }
        let to = at.rect(size, in: home.visibleFrame).insetBy(dx: -StripView.margin, dy: -StripView.margin)
        face.side = at.side ?? .right; if face.away, !canHide { face.away = false }          // another screen was put there
        if gently, !calm { NSAnimationContext.runAnimationGroup { $0.duration = 0.25; $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1); window.animator().setFrame(to, display: true) } completionHandler: { [weak self] in self?.sense() } }
        else { window.setFrame(to, display: true); sense(); rest() }
    }
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Slipped away at a side: that is where Crewbar lives then, and where a card comes from, as high up as the rings.
    var lives: (berth: Berth, screen: NSScreen)? {
        guard let side = at.side, canHide, !face.agents.isEmpty, let h = Self.home else { return nil }
        let room = h.visibleFrame, top = at.rect(size, in: room).maxY
        return (Berth(corner: CGPoint(x: side == .left ? room.minX + Berth.gap : room.maxX - Berth.gap - Panel.width, y: top), width: Panel.width, in: room), h)
    }
    /// A card or the panel lies over them: they stay away, handle and all, until it has gone. One thing at a time.
    func cover(_ r: NSRect?, by what: String) {
        lids[what] = r
        let c = lids.values.contains { $0.intersects(pill.insetBy(dx: -Berth.gap, dy: 0)) }
        guard c != face.covered else { return }
        face.covered = c; rest(after: 0); sense()
    }

    // MARK: Coming and going

    /// Out while the mouse is on it, away a moment after. Sure: asked for by a press, not by merely being there.
    fileprivate func mouse(_ on: Bool, sure: Bool = false) { over = on; if !on { face.over = nil }; rest(after: sure ? 0 : on ? 0.15 : 0.4, sure: sure) }          // just passing by is not asking for it
    private func rest(after wait: Double = 0.4, sure: Bool = false) {
        turn?.cancel()
        let away = canHide && !window.dragging && (face.covered || !over && open == nil && !asked)
        guard away != face.away else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !away, !sure, NSEvent.pressedMouseButtons != 0 { over = false; return }          // a scroll bar taken hold of along that edge: once the button is up and the mouse moves there, it counts again
            face.away = away; sense()
        }
        turn = w; DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: w)
    }
    /// What the mouse has to touch: the rings, or, while they are away, the very edge of the screen for as long as they are. Thin, so the scroll bars along that edge stay free.
    private func sense() {
        guard let v = window.contentView else { return }
        var r = NSRect(origin: .zero, size: window.frame.size).insetBy(dx: StripView.margin, dy: StripView.margin)
        if face.covered { r = .zero } else if face.away { r = NSRect(x: face.side == .left ? r.minX - Berth.gap : r.maxX + Berth.gap - Self.touch, y: r.minY, width: Self.touch, height: r.height) } else { r = r.insetBy(dx: -Berth.gap, dy: -Berth.gap) }
        window.sense(r, in: v)
        let inside = r.contains(window.mouseLocationOutsideOfEventStream); if inside != over { mouse(inside) }
    }

    // MARK: The hand

    /// A ring, or the dots under the last one.
    private func cell(at p: NSPoint) -> String? {
        let y = window.frame.height - StripView.margin - StripView.pad - p.y, n = Int(y / StripView.step)
        return !grabs(p) || y < 0 || face.agents.isEmpty ? nil : n < face.agents.count ? face.agents[n].id : Rings.more
    }
    fileprivate func grabs(_ p: NSPoint) -> Bool { !face.away && NSRect(origin: .zero, size: window.frame.size).insetBy(dx: StripView.margin, dy: StripView.margin).contains(p) }
    /// A press that landed on the shadow of the details instead.
    func take(_ at: NSPoint) -> Bool { guard let id = cell(at: window.convertPoint(fromScreen: at)) else { return false }; tap(id); return true }
    fileprivate func down(_ p: NSPoint?) { if let p, !face.away, !grabs(p) { leave() }; if face.away { if p != nil { mouse(true, sure: true) }; return }; face.down = p.flatMap(cell) }
    fileprivate func click(_ p: NSPoint) { down(nil); if let id = cell(at: p) { tap(id) } }
    private func tap(_ id: String) { if id == Rings.more { DispatchQueue.main.async { [weak self] in self?.options(nil) } } else { press(id) } }          // a menu holds everything up while it is there: not from inside a press
    private func press(_ id: String) {
        guard let n = face.agents.firstIndex(where: { $0.id == id }) else { return }
        go(id, pill, pill.maxY - StripView.pad - StripView.step * CGFloat(n) - 23)          // the middle of the ring
    }
    fileprivate func move(_ p: NSPoint) {
        if face.away { if !over, NSEvent.pressedMouseButtons == 0 { mouse(true) }; return }          // the button that held a scroll bar is up again
        let id = cell(at: p); if id != face.over { face.over = id }
    }
    /// Everything there is to decide, the same lines as behind the panel's dots: by the dots here, or by the other mouse button anywhere on the rings.
    fileprivate func options(_ e: NSEvent?) {
        guard let v = window.contentView, e.map({ grabs($0.locationInWindow) }) ?? true else { return }
        leave(); face.down = nil; asked = true; rest(after: 0, sure: true)          // asked for by VoiceOver while they are away, they come out for it
        let m = Options.shared.menu
        if let e { NSMenu.popUpContextMenu(m, with: e, for: v) } else {          // beside the dots, towards the middle of the screen, and all of it on the screen
            let room = (window.screen ?? Self.home)?.visibleFrame ?? pill, top = pill.minY + StripView.pad + StripView.foot
            m.popUp(positioning: nil, at: NSPoint(x: face.side == .left ? pill.maxX + 6 : pill.minX - 6 - m.size.width, y: min(room.maxY, max(top, room.minY + 4 + m.size.height))), in: nil)
        }
        asked = false; sense(); rest()
    }
    fileprivate func drag() {
        face.down = nil; if !face.held { face.held = true; face.over = nil; turn?.cancel(); leave() }
        guard let screen = Mooring.under ?? window.screen else { return }
        if let n = nested(on: screen) { moor.mark(n, under: window); return }
        let b = Berth(pill, in: screen.visibleFrame)
        moor.mark(b.side == nil ? nil : b.rect(size, in: screen.visibleFrame), corner: StripView.corner, under: window)
    }
    fileprivate func drop() {
        face.held = false; moor.clear()
        if let screen = Mooring.under ?? window.screen {
            if nested(on: screen) != nil { window.orderOut(nil); DispatchQueue.main.async { [back] in back() }; return }
            Self.screen = Int(screen.displayID); at = Berth(pill, in: screen.visibleFrame); Self.berth = at
        }
        settle(gently: true); rest()
    }
    /// Pulled up under the icon again: the panel they would go back into.
    private func nested(on screen: NSScreen) -> NSRect? { nest().flatMap { $0.screen == screen && Berth.back(pill, under: $0.rect, in: screen.visibleFrame) ? $0.rect : nil } }
}

/// What the strip shows right now.
private final class Rings: ObservableObject {
    @Published var agents: [Agent] = []
    @Published var asked: Set<String> = []                                // who has a question here
    @Published var mood = Agent.Mood.quiet
    @Published var over: String?
    @Published var open: String?
    @Published var side = Berth.Side.right
    @Published var away = false
    @Published var covered = false                                        // a card lies over them
    @Published var held = false
    @Published var down: String?
    var press: (String) -> Void = { _ in }                                // for VoiceOver, the mouse goes by the window
    static let more = "···"                                               // the dots under the last ring, where an agent's name would be
}

/// A press goes to the ring, a pull moves all of it. The keyboard stays where it was.
private final class StripWindow: NSPanel {
    weak var owner: Strip?
    private(set) var dragging = false
    private var from: NSPoint?, start = NSPoint.zero, area: NSTrackingArea?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    func sense(_ r: NSRect, in v: NSView) {
        if let area { if area.rect == r { return }; v.removeTrackingArea(area) }
        area = NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self); v.addTrackingArea(area!)
    }
    override func mouseMoved(with e: NSEvent) {
        if from != nil, NSEvent.pressedMouseButtons == 0 { from = nil; if dragging { dragging = false; owner?.drop() } else { owner?.down(nil) } }          // let go where nobody told us
        owner?.move(e.locationInWindow)
    }
    override func mouseEntered(with e: NSEvent) { if e.trackingArea === area { owner?.mouse(true) } }
    override func mouseExited(with e: NSEvent) { if e.trackingArea === area { owner?.mouse(false) } }
    override func sendEvent(_ e: NSEvent) {
        let m = e.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation, p = convertPoint(fromScreen: m)          // where it was when this happened, not where it has got to since
        switch e.type {
        case .leftMouseDown: if owner?.grabs(p) == true { from = m; start = frame.origin }; owner?.down(p)
        case .leftMouseDragged:
            guard let from else { return }
            if !dragging, hypot(m.x - from.x, m.y - from.y) < 4 { return }
            dragging = true; setFrameOrigin(NSPoint(x: start.x + m.x - from.x, y: start.y + m.y - from.y)); owner?.drag()
        case .leftMouseUp:
            guard from != nil else { return }
            from = nil; if dragging { dragging = false; owner?.drop() } else { owner?.click(p) }
        case .rightMouseDown: if from == nil { owner?.options(e) }
        default: super.sendEvent(e)
        }
    }
}

private struct StripView: View {
    static let width: CGFloat = 64, corner: CGFloat = 24, margin: CGFloat = 32, pad: CGFloat = 7, step: CGFloat = 69, foot: CGFloat = 28          // each ring with its number and the room between, and the dots under the last
    static func height(_ n: Int) -> CGFloat { pad * 2 + step * CGFloat(max(n, 1)) + foot }
    @ObservedObject var face: Rings
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.accessibilityDifferentiateWithoutColor) private var plain
    var body: some View {
        let out: CGFloat = face.side == .left ? -1 : 1
        rings.modifier(Glass(corner: Self.corner, lifted: true)).scaleEffect(face.held ? 1.03 : 1)
            .offset(x: face.away && !calm ? out * (Self.width + Berth.gap + Self.margin) : 0).opacity(face.away ? 0 : 1)
            .overlay(alignment: face.side == .left ? .leading : .trailing) { handle.offset(x: out * (Berth.gap - 3)).opacity(face.away && !face.covered ? 1 : 0) }
            .padding(Self.margin)
            .animation(calm ? .easeOut(duration: 0.15) : .spring(duration: 0.28, bounce: 0), value: face.away)
            .animation(calm ? nil : .spring(duration: 0.2, bounce: 0), value: face.held)
    }
    private var rings: some View {
        TimelineView(.everyMinute) { t in
            VStack(spacing: 0) {
                ForEach(face.agents) { a in
                    let (dot, sign): (Color?, String?) = a.asking > 0 || face.asked.contains(a.id) ? (.orange, "questionmark") : a.failed > 0 ? (.red, "xmark") : a.working > 0 ? (.green, "play.fill") : (nil, nil), number = a.share(at: t.date)
                    VStack(spacing: 4) {
                        Ring(agent: a, now: t.date, side: 40, line: 3, icon: 20, dot: dot, sign: plain ? sign : nil)
                        Text(a.caption(at: t.date)).font(.system(size: 11, weight: number == nil ? .medium : .semibold).monospacedDigit()).lineLimit(1).frame(height: 14)
                            .foregroundStyle(a.isLow(at: t.date) ? AnyShapeStyle(.red) : number == nil || a.isStale(at: t.date) ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    }
                    .frame(width: Self.width, height: Self.step).help(face.away ? "" : tip(a, t.date))
                    .background { RoundedRectangle(cornerRadius: Self.corner - 6, style: .continuous).fill(Wash(face.down == a.id ? 0.18 : face.over == a.id || face.open == a.id ? 0.11 : 0)).padding(.horizontal, 6) }
                    .accessibilityElement(children: .ignore).accessibilityLabel((asks(a).map { $0 + say(", ", "，") } ?? "") + Glance.spoken(a, now: t.date)).accessibilityAddTraits(.isButton).accessibilityAction { face.press(a.id) }
                }
                dots
            }
            .padding(.vertical, Self.pad).frame(width: Self.width, height: Self.height(face.agents.count))
        }
    }
    /// What there is to decide, as at the foot of the panel.
    private var dots: some View {
        Image(systemName: "ellipsis").fontWeight(.semibold).foregroundStyle(.secondary).frame(width: 24, height: 24)
            .background { Circle().fill(Wash(face.down == Rings.more ? 0.18 : face.over == Rings.more ? 0.11 : 0)) }
            .frame(width: Self.width, height: Self.foot).help(face.away ? "" : say("Options", "选项"))
            .accessibilityElement(children: .ignore).accessibilityLabel(say("Options", "选项")).accessibilityAddTraits(.isButton).accessibilityAction { face.press(Rings.more) }
    }
    private func tip(_ a: Agent, _ now: Date) -> String { let w = Glance.of(a, now: now); return [w.title, [asks(a), w.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")].filter { !$0.isEmpty }.joined(separator: "\n") }
    /// A question that only came here, which its own files do not tell.
    private func asks(_ a: Agent) -> String? { a.asking == 0 && face.asked.contains(a.id) ? say("Waiting for you", "等待回复") : nil }
    /// Quiet, until somebody waits or something failed.
    private var handle: some View {
        let mood = face.mood
        return Capsule().fill(mood == .waiting ? AnyShapeStyle(.orange) : mood == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(Color(white: 0.6).opacity(0.75)))
            .overlay { Capsule().strokeBorder(.black.opacity(0.15), lineWidth: 0.5) }.frame(width: 4, height: plain && (mood == .waiting || mood == .failed) ? 64 : 44).accessibilityHidden(true)          // VoiceOver goes to the rings themselves
    }
}
/// Where it will go when you let go.
struct Slot: View {
    let corner: CGFloat
    var body: some View { let s = RoundedRectangle(cornerRadius: corner, style: .continuous); s.fill(Color(white: 0.6).opacity(0.2)).overlay { s.strokeBorder(.white.opacity(0.28), lineWidth: 1) }.overlay { s.strokeBorder(.black.opacity(0.16), lineWidth: 0.5) } }
}
extension NSScreen { var displayID: CGDirectDisplayID { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0 } }
