import AppKit
import Combine
import CrewbarCore
import SwiftUI

/// The status item and its panel, behaving the way the system's own do: opens on mouse down, stays lit while open,
/// closes on Escape, a second click, a click anywhere else, or a switch to another app or space. Merely losing the
/// keyboard is no reason to close: other apps take it back whenever they like.
final class Shell: NSObject {
    private let store: Store
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    static let fade = 0.13
    private var window: PanelWindow?, going: PanelWindow?, stay = Stay(), moor = Mooring(), elsewhere: Any?, around: Any?, tall: CGFloat = 0, wanted: CGFloat = 0, last: CGFloat = 360, hold: AnyCancellable?, look: Look?, asked: AnyCancellable?, span: ClosedRange<CGFloat> = 0...0          // last: how tall the panel was under the icon
    private lazy var cards = Cards(store: store, door: door, spot: { [weak self] in self?.place() }, busy: { [weak self] in self?.window != nil }, lives: { [weak self] in self?.strip?.lives }, covers: { [weak self] in self?.strip?.cover($0, by: "card") })
    private let door: Door
    private var home: NSRunningApplication?                                                // the app in front when the panel opened

    init(store: Store, door: Door) {
        self.store = store; self.door = door
        super.init()
        item.autosaveName = "Crewbar"
        item.button?.target = self; item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: 0, weight: .regular)
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(switched), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(switched), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(again), name: Pass.changed, object: nil)
        hold = store.$agents.sink { [weak self] in self?.show(Look(agents: $0, asks: self?.door.asks ?? [])) }
        asked = door.$asks.receive(on: DispatchQueue.main).sink { [weak self] _ in guard let self else { return }; show(Look(agents: store.agents, asks: door.asks)); cards.look(); store.notes?.again() }
    }

    private var over: DispatchWorkItem?
    @objc private func again() { show(Look(agents: store.agents, asks: door.asks)) }
    private func show(_ new: Look) {
        guard new != look, let b = item.button else { return }
        look = new
        b.image = new.image; b.title = new.loud ? " \(new.count)\(new.mood == .failed ? "!" : "")" : ""
        let until = Pass.until, allowing = new.pass ? say("Allowing automatically until \(when(until))", "自动允许至 \(when(until))") : nil
        b.setAccessibilityLabel("Crewbar\(say(", ", "，"))\(tell(new.mood, new.count))" + (allowing.map { say(", ", "，") + $0 } ?? "")); b.toolTip = allowing
        over?.cancel(); over = nil
        if new.pass, !demo { let w = DispatchWorkItem { [weak self] in self?.again() }; over = w; DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(1, until.timeIntervalSinceNow + 1), execute: w) }          // by the clock on the wall, so it is over on time after a sleep too
    }

    /// Where the bars are and how they look, for the backdrop to draw them again.
    var mark: (at: NSRect, look: Look)? { item.button?.window.map { ($0.frame, look ?? Look(agents: store.agents, asks: [])) } }

    /// Either button, as with the system's own icons.
    @objc func toggle() { window == nil ? open() : close() }

    /// Where something hangs from the icon: its left edge with the margin, and its top.
    private func place() -> (x: CGFloat, top: CGFloat, tip: CGFloat, screen: NSScreen)? {
        guard let b = item.button, let bar = b.window, let screen = bar.screen ?? NSScreen.main else { return nil }
        let room = screen.visibleFrame; var spot = bar.convertToScreen(b.convert(b.bounds, to: nil))
        if !NSScreen.screens.contains(where: { $0.frame.intersects(spot) && spot.midY > $0.frame.midY }) { spot = NSRect(x: room.maxX, y: room.maxY, width: 0, height: 0) }
        return (min(max(spot.minX - Panel.margin, room.minX), room.maxX - Panel.width - Panel.margin * 2), min(room.maxY, spot.minY), spot.midX, screen)
    }

    /// The rings on their own, when they are wanted.
    private var strip: Strip?
    func float() {
        if beside != nil { close() }; strip?.close(); strip = nil
        guard Strip.on else { return }
        strip = Strip(store: store, door: door, go: { [weak self] in self?.pressed($0, beside: $1, at: $2) }, leave: { [weak self] in if self?.beside != nil { self?.close() } },
                      nest: { [weak self] in self?.place().map { (NSRect(x: $0.x + Panel.margin, y: $0.top - Panel.gap - (self?.last ?? 360), width: Panel.width, height: self?.last ?? 360), $0.screen) } },
                      back: { [weak self] in Strip.on = false; self?.float(); self?.open() })          // pulled back up under the icon: the panel again, and nothing at the side
    }
    private var beside: String?
    /// To whoever waits, otherwise the panel opens next to the rings. Pressed again, it closes.
    private func pressed(_ id: String, beside pill: NSRect, at ring: CGFloat) {
        guard let a = store.agents.first(where: { $0.id == id }) else { return }
        if window != nil, beside == id { close(); return }
        if !door.asks.contains(where: { $0.agent == id }), let j = (a.jobs.first { $0.state == .asking } ?? a.jobs.first { $0.state == .failed }), Icons.place(of: j, by: a) != nil { close(); Icons.open(a, for: j) } else { open(at: id, beside: pill, ring: ring) }
    }

    func open(at agent: String? = nil, beside pill: NSRect? = nil, ring: CGFloat = 0) {
        if window != nil, agent != nil { close() }                                        // already open on another page
        guard window == nil, let b = item.button, let bar = b.window, let screen = bar.screen ?? NSScreen.main else { return }
        going?.contentView = nil; going?.close(); going = nil                            // still on its way out: never two at once
        store.refresh()
        var room = screen.visibleFrame, spot = bar.convertToScreen(b.convert(b.bounds, to: nil))
        if !NSScreen.screens.contains(where: { $0.frame.intersects(spot) && spot.midY > $0.frame.midY }) { spot = NSRect(x: room.maxX, y: room.maxY, width: 0, height: 0) }          // no room for the icon: hang from the corner
        room.size.height = min(room.maxY, spot.minY) - room.minY                          // over a full-screen app the menu bar is not counted, so hang from the bars themselves
        var x = min(max(spot.minX - Panel.margin, room.minX), room.maxX - Panel.width - Panel.margin * 2), tip = spot.midX - x, tallest = room.height - Panel.gap - Panel.margin
        moor.hung = NSPoint(x: x + Panel.margin, y: room.maxY - Panel.gap); moor.high = 0
        if let pill {          // beside the rings, on whichever side has the room
            guard let there = NSScreen.screens.first(where: { $0.frame.intersects(pill) })?.visibleFrame else { return }          // their screen has just gone
            room = there; let left = pill.midX > there.midX
            x = min(max(left ? pill.minX - 8 - Panel.width : pill.maxX + 8, there.minX + 8), there.maxX - 8 - Panel.width) - Panel.margin; spot = NSRect(x: left ? pill.minX : pill.maxX, y: 0, width: 0, height: 0)
            room.size.height = min(max(pill.maxY + Panel.gap, there.minY + 420), there.maxY) - there.minY
            tip = spot.midX - x; tallest = room.height - Panel.gap - Panel.margin
        }
        let from = pill.map { p in (side: p.midX > room.midX ? Berth.Side.right : .left, level: max(0, room.maxY - Panel.gap - ring)) }
        let size = NSSize(width: Panel.width + Panel.margin * 2, height: room.height + Panel.head)
        stay = Stay(); let w = PanelWindow(contentRect: NSRect(origin: NSPoint(x: x, y: room.minY), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.level = .popUpMenu          // it reaches behind the menu bar for its shadow. As long as nobody sets ignoresMouseEvents, clicks on a shadow go to what lies under it
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]; w.isReleasedWhenClosed = false; w.animationBehavior = .none
        w.contentView = NSHostingView(rootView: Panel(store: store, door: door, stay: stay, tip: tip, beside: from, start: agent, tallest: demo && CommandLine.arguments.contains("--low") ? 300 : tallest, close: { [weak self] in self?.close() }, resized: { [weak self] in self?.span = $0.minX...$0.maxX; self?.fit($0.height) }, solid: { [weak w] in w?.solid = $0 }))
        w.dismiss = { [weak self] in self?.close() }
        w.stroke = { [weak self] e in          // your own keys answer the card in the panel, when there is one
            guard let self, let ask = door.asks.first, door.settled[ask.id] == nil, let spot = Keys.shared.spot(for: e), spot == .no || ask.way != .there else { return false }
            if !e.isARepeat { Keys.shared.hold(spot) }; return true
        }
        if pill == nil {          // taken by the hand it goes along. Let go at a side of the screen, it leaves the rings there on their own; anywhere else it goes back under the icon, its one home
            w.pull = { [weak self, weak w] in if let self, let w { moor.mark(folds(w)?.to, corner: Strip.round, under: w) } }
            w.drop = { [weak self, weak w] in
                guard let self, let w else { return }
                moor.clear()
                guard let f = folds(w) else { moor.settle(w, at: rest(w)); return }
                Strip.dock(f.to, on: f.screen); close(); float()
            }
        }
        window = w; tall = 0; beside = pill == nil ? nil : agent; strip?.open = beside; cards.look()
        home = NSWorkspace.shared.frontmostApplication.flatMap { $0 == .current ? nil : $0 }
        w.makeKeyAndOrderFront(nil)
        elsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
        around = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in      // the clear part of our own window counts as elsewhere
            guard let self, e.window === w, tall > 0 else { return e }
            guard !NSRect(x: span.lowerBound, y: w.frame.height - Panel.head - Panel.gap - tall, width: span.upperBound - span.lowerBound, height: tall).contains(e.locationInWindow) else { return e }
            if e.type == .leftMouseDown, strip?.take(w.convertPoint(toScreen: e.locationInWindow)) == true { return nil }          // our shadow lies over the rings next to it
            close(); return nil
        }
        if pill == nil { DispatchQueue.main.async { b.highlight(true) } }                                    // the click itself clears the highlight, so light it after
    }

    /// The rings the panel in the hand would leave: only at a side, and not while it is still about where it hangs.
    private func folds(_ w: PanelWindow) -> (to: NSRect, screen: NSScreen)? {
        guard let screen = Mooring.under else { return nil }
        let glass = NSRect(x: w.frame.minX + Panel.margin, y: w.frame.maxY - Panel.head - Panel.gap - tall, width: Panel.width, height: tall)
        guard abs(glass.minX - moor.hung.x) >= Berth.near || abs(glass.maxY - moor.hung.y) >= Berth.near else { return nil }
        return Strip.slot(for: glass, of: store.agents, on: screen).map { ($0, screen) }
    }

    /// The window is only as tall as the panel. It grows at once and shrinks after the row has finished folding.
    private func fit(_ height: CGFloat) {
        guard let w = window else { return }
        if beside == nil { w.card = CGRect(x: span.lowerBound, y: Panel.head + Panel.gap, width: span.upperBound - span.lowerBound, height: height) }          // what a hand can take hold of
        let wait = height < tall ? 0.3 : 0
        wanted = height; if wait == 0 { tall = height }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, window === w, wanted == height else { return }
            tall = height; moor.high = height; if beside == nil { last = height }
            if !w.dragging { w.setFrame(rest(w), display: true) }          // in the hand it keeps its size, and gets the right one when it is let go
            if beside == nil { strip?.cover(NSRect(x: moor.hung.x, y: moor.hung.y - height, width: Panel.width, height: height), by: "panel") }
        }
    }
    /// The window around the panel as tall as it is now. Its top stays: under the icon, or beside the rings.
    private func rest(_ w: PanelWindow) -> NSRect {
        let full = tall + Panel.head + Panel.gap + Panel.margin
        guard beside == nil else { return NSRect(x: w.frame.minX, y: w.frame.maxY - full, width: w.frame.width, height: full) }
        return NSRect(x: moor.hung.x - Panel.margin, y: moor.hung.y + Panel.gap + Panel.head - full, width: w.frame.width, height: full)
    }

    @objc private func switched(_ n: Notification) {
        DispatchQueue.main.async { self.cards.look() }
        guard window != nil, !demo else { return }
        if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            if app == .current { return }
            if home == nil { home = app }                                                 // opened from the Finder or Dock: focus going back where it was
            if app == home { return }
        }
        close()
    }

    func close() {
        guard let w = window else { return }
        window = nil; going = w; w.ignoresMouseEvents = true; beside = nil; strip?.open = nil; strip?.cover(nil, by: "panel"); moor.clear()
        for m in [elsewhere, around].compactMap({ $0 }) { NSEvent.removeMonitor(m) }
        elsewhere = nil; around = nil
        item.button?.highlight(false); DispatchQueue.main.async { self.cards.look() }
        stay.gone = true                                                                    // the glass draws back to the icon while it fades
        NSAnimationContext.runAnimationGroup({ $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : Self.fade; $0.timingFunction = CAMediaTimingFunction(name: .easeOut); w.animator().alphaValue = 0 }, completionHandler: { [weak self] in w.contentView = nil; w.close(); if self?.going === w { self?.going = nil } })
    }
}

/// Tells the panel that its window is closing.
final class Stay: ObservableObject { @Published var gone = false }

final class PanelWindow: Pulled {
    var dismiss: () -> Void = {}
    var stroke: (NSEvent) -> Bool = { _ in false }
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ e: NSEvent) { if e.type != .keyDown || !stroke(e) { super.sendEvent(e) } }
    override func cancelOperation(_ sender: Any?) { dismiss() }
}

/// The mark, quiet until somebody waits or something failed. Then it takes a colour and says how many.
struct Look: Equatable {
    var mood = Agent.Mood.quiet, count = 0
    var pass = Pass.live && !Quiet.on                                      // a click's worth is being allowed for you: the mark says so for as long as it is. Paused, nothing is

    /// A question of a session that already counts as waiting is not counted twice.
    init(agents: [Agent], asks: [Ask]) {
        (mood, count) = Agent.mood(agents)
        let known = Set(agents.flatMap(\.jobs).filter { $0.state == .asking }.map(\.id)), new = asks.filter { !known.contains($0.session) }.count
        if new > 0 { count = (mood == .waiting ? count : 0) + new; mood = .waiting }
    }

    var loud: Bool { mood == .waiting || mood == .failed }
    var image: NSImage {
        let icon = NSImage(size: NSSize(width: pass ? 28 : 17, height: 13), flipped: false) { [self] _ in
            let ink = mood == .waiting ? NSColor.systemOrange : mood == .failed ? .systemRed : .black
            ink.setFill()
            for (i, h) in [7.0, 13, 10, 12].enumerated() { NSBezierPath(roundedRect: NSRect(x: Double(i) * 4.5, y: 0, width: 3, height: h), xRadius: 1.5, yRadius: 1.5).fill() }
            if pass {          // a small tick beside the bars
                let tick = NSBezierPath(); tick.move(to: NSPoint(x: 20.4, y: 5.6)); tick.line(to: NSPoint(x: 22.9, y: 3)); tick.line(to: NSPoint(x: 27, y: 9.4))
                tick.lineWidth = 1.7; tick.lineCapStyle = .round; tick.lineJoinStyle = .round; ink.setStroke(); tick.stroke()
            }
            return true
        }
        icon.isTemplate = !loud
        return icon
    }
}
