import Carbon.HIToolbox
import CrewbarCore
import SwiftUI

/// Everything in the panel that can be highlighted and pressed.
enum Spot: Hashable { case agent(String), credit(Credit.ID), back, now(UUID), job(String, String), drop(String, String), app(String), more, no, yes, step, words(String) }          // words are for VoiceOver to stop at, not to press

/// Rings for the agents, small tiles for leftover credits, two lines at the bottom. The detail page is still there, from the context menu.
struct Panel: View {
    static let width: CGFloat = 336, margin: CGFloat = 40, gap: CGFloat = 5, corner: CGFloat = 26, head: CGFloat = 24      // the head is the window's part behind the menu bar, or the shadow would end in a straight line there; the margin leaves room for the shadow; the width splits into three and four without a remainder
    static let edge: CGFloat = 16                                         // from the glass to what is on it
    static let brim: CGFloat = 10                                         // from the glass to a button at its bottom, so that both curves share a centre
    private static let backTab = KeyEquivalent("\u{19}")                    // what Shift-Tab arrives as
    private static let erase = KeyEquivalent("\u{7F}")                      // what the Delete key arrives as: SwiftUI's own .delete is another character, and never comes
    @ObservedObject var store: Store
    @ObservedObject var door: Door
    @ObservedObject var stay: Stay
    let tip: CGFloat                                                      // where the icon is, from the left edge of the window
    var beside: (side: Berth.Side, level: CGFloat)?                       // opened from the floating rings: the side they are on, and how far down the ring is. Then there is this one page, and no way back to four more rings
    let start: String?                                                    // the agent to open at, when a widget ring was clicked
    let tallest: CGFloat, close: () -> Void, resized: (CGRect) -> Void
    var solid: ([CGRect]) -> Void = { _ in }                              // where its hold buttons are: a pull that starts on one is the button's
    @State private var inside: String?                                    // the agent being looked at, none on the front page
    @State private var order: [String] = []
    @State private var here = false                                       // it has come out of the icon
    @State private var tall: [String: CGFloat] = [:]                      // how tall each page wants to be
    @State private var was: CGFloat?                                      // the page before it, until the new one is measured
    @State private var room: CGFloat = 0                                  // the height of it all, there at once while the glass is still on its way
    @State private var above: CGFloat = 0                                 // a question over a detail page
    @State private var turned = Date.distantPast                          // when the page changed
    @State private var trip = 0                                           // counts the changes of page. A page that comes back while it is still leaving is a new one, or it would run its way out in reverse, over the other
    @State private var lit: Spot?                                         // the one highlighted cell, by mouse or by arrow keys
    @State private var down = false
    @ObservedObject private var keys = Keys.shared
    @State private var step = Join.step                                   // setting up: what is still missing
    @State private var byKey = 0                                          // counts arrow presses, so only those scroll
    @State private var pointer = Pointer()
    @State private var presses = 0                                        // of the mouse, anywhere on the panel
    @State private var spread = false                                     // all the leftover credits are out
    @State private var kept = false                                       // by a click, so until the panel closes
    @State private var turn: DispatchWorkItem?                            // and what will change that
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var heard: Spot?                      // VoiceOver goes where the arrow keys go
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        ScrollViewReader { reader in
            measured
                .onChange(of: byKey) { follow(reader) }
                .onChange(of: spread) { if !pointer.byHand { DispatchQueue.main.async { follow(reader) } } }          // the cell the keys went to was still folded away
        }
        .frame(width: Self.width + Self.margin * 2, height: room, alignment: .top)
        .scaleEffect(calm ? 1 : stay.gone ? 0.96 : here ? 1 : 0.94, anchor: UnitPoint(x: tip / (Self.width + Self.margin * 2), y: beside.map { room > 0 ? min($0.level / room, 1) : 0 } ?? 0)).offset(x: here || calm ? 0 : beside.map { $0.side == .left ? -6 : 6 } ?? 0, y: here || calm || beside != nil ? 0 : -6)
        .animation(calm ? nil : .spring(duration: 0.24, bounce: 0.05), value: here).animation(calm ? nil : .easeOut(duration: Shell.fade), value: stay.gone)
        .opacity(here ? 1 : 0).animation(.easeOut(duration: 0.09), value: here)          // solid at once, while it still moves
        .onChange(of: height, initial: true) { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { room = height } }
        .onChange(of: height > 0, initial: true) { if height > 0, !here { here = true } }          // not before it knows its size
        .padding(.top, Self.head + Self.gap).padding(.bottom, Self.margin)
        .frame(maxHeight: .infinity, alignment: .top)
        .onPreferenceChange(Solid.self) { solid($0) }
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .tab, Self.backTab], action: move)
        .onKeyPress(keys: [.return, .space, Self.erase, .escape], phases: [.down, .repeat], action: act)
        .onKeyPress(keys: ["q", "i", ","], phases: .down, action: command)
        .environment(\.pointer, pointer)
        .environment(\.heard, $heard)
        .onChange(of: heard) { if let heard { lit = heard; pointer.hold() } }                       // and Return presses what VoiceOver is on
        .onChange(of: ground, initial: true) {
            pointer.spots = Set(ground); if let l = lit, !pointer.spots.contains(l) { lit = nil }          // a line that goes takes its highlight along
            settle()
        }
        .onChange(of: wanted) { unfold() }
        .onChange(of: presses) { if lit == .words("spare") || lit == purse.dropFirst(2).first.map({ .credit($0.id) }) { keep() } }          // the third cell, whichever of the two is there by now
        .onChange(of: height, initial: true) { if height > 0 { tell() }; settle() }                                          // a question came or went, and everything below it moved
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in pointer.look() }          // while a menu is up, no cell hears the mouse leave
        .onChange(of: store.agents.map(\.id)) { if order.isEmpty { order = Agent.inOrder(store.agents).map(\.id) } }          // opened before the first reading
        .onReceive(NotificationCenter.default.publisher(for: .init("tour"))) { n in if demo { go(n.object as? String) } }
        .onAppear {
            pointer.presses = $presses
            focused = true; order = Agent.inOrder(store.agents).map(\.id); inside = start; pointer.hold(); hear(beside == nil ? spots.first : .words("head"))          // the mouse has the say once it moves
            if demo, CommandLine.arguments.contains("--open") { inside = crew.first?.id }; if demo, CommandLine.arguments.contains("--peek") { lit = crew.first.map { .agent($0.id) } }
        }
    }
    /// Lights up whatever has come under the mouse, at once and again when the page lies still.
    private func settle() { for wait in [0, 0.25] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { pointer.look() } } }
    /// Once per press. A key that stays down is swallowed, or it would run on into the next page.
    private func act(_ k: KeyPress) -> KeyPress.Result {
        if k.phase == .repeat { return .handled }
        if k.modifiers.contains(.command) {                                  // Command-Return allows, Command-Delete held for a moment does not
            guard let ask = open else { return .ignored }
            if k.key == .return, ask.firm { keys.hold(.yes) } else if k.key == Self.erase { keys.hold(.no) } else { return .ignored }
            return .handled
        }
        switch k.key {
        case .escape:
            if chosen == nil { return .ignored }                             // on to the window, which closes itself
            press(.back)
        case Self.erase:
            guard lit == .step else { return .ignored }
            later()
        default:
            guard let lit else { return .ignored }
            if lit == .no || lit == .yes, let ask = open, lit == .no || ask.firm { keys.hold(lit) } else { press(lit) }          // held here too
        }
        return .handled
    }
    private func command(_ k: KeyPress) -> KeyPress.Result {
        guard k.modifiers.contains(.command) else { return .ignored }
        if k.key == "q" { NSApp.terminate(nil); return .handled }
        if k.key == "," { close(); Settings.show(); return .handled }
        guard chosen == nil, case .agent(let id) = lit else { return .ignored }
        show(id); return .handled
    }
    /// As tall as it wants to be, whatever the window is right now: the first time there is no height yet, and words squeezed into none stay squeezed.
    private var measured: some View {
        page.frame(width: Self.width).fixedSize(horizontal: false, vertical: true)
            .padding(.leading, Self.margin).frame(width: Self.width + Self.margin * 2, alignment: .leading)
    }
    private func tell() { resized(CGRect(x: Self.margin, y: 0, width: Self.width, height: height)) }

    /// The order is settled when the panel opens, so no cell slips away from under the mouse.
    private var crew: [Agent] { order.isEmpty ? Agent.inOrder(store.agents) : store.agents.sorted { (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99) } }
    /// First the ones with a ring, then the ones that are only an icon.
    private var apps: [Agent] { ringed + mute }
    private var ringed: [Agent] { crew.filter { !$0.loose && !isMute($0) } }
    private var mute: [Agent] { crew.filter(isMute) }
    private func isMute(_ a: Agent) -> Bool { a.isMute() && queued(a) == 0 }
    private var purse: [Credit] { Agent.purse(crew) }
    private var chosen: Agent? { store.agents.first { $0.id == inside } }

    private var pane: CGFloat? { tall[chosen?.id ?? ""] ?? was }
    /// The question above the page, and the gap below it.
    private var over: CGFloat { door.asks.isEmpty || above == 0 ? 0 : above + 8 }
    /// Where the glass is going, not where it is: the window must not follow a spring.
    private var height: CGFloat { shown.map { $0 + over } ?? 0 }
    /// As much of the page as the screen has room for. The rest scrolls inside the glass, which keeps its corners.
    private var most: CGFloat { max(120, tallest - over) }
    private var shown: CGFloat? { pane.map { min($0, most) } }

    /// Gone at the edge once as much lies beyond it as the fade is high.
    static func fade(_ beyond: CGFloat, _ high: CGFloat, from edge: UnitPoint) -> some View {
        LinearGradient(colors: [.black.opacity(1 - min(1, max(0, beyond) / max(1, high))), .black], startPoint: edge, endPoint: edge == .top ? .bottom : .top).frame(height: high)
    }

    // MARK: what is on the page

    private var page: some View {
        Pool {
            VStack(spacing: 0) {
                if let ask = door.asks.first { measured(card(ask)).modifier(Glass()).padding(.bottom, 8).transition(.opacity) }          // a question is never out of sight, and never moves when the page does
                ZStack(alignment: .top) {                                    // one pane for both pages: it flows to its new size while one fades out where the next fades in
                    if let a = chosen {
                        sized(a.id) { TimelineView(.everyMinute) { _ in Detail(agent: a, now: Date(), most: most, queue: door.waiting.filter { $0.agent == a.id }, alone: beside != nil, lit: $lit, press: press) } }
                    } else {
                        sized(nil) { TimelineView(.everyMinute) { _ in Fit(most: most, gives: 0) { Rolling { front(Date()) }; base(Date()) } } }          // nothing here is finer than a minute. The clock itself: the last tick may be a minute old
                            .task { while !Task.isCancelled { step = Join.step; try? await Task.sleep(for: .seconds(2)) } }
                    }
                }
                .frame(maxWidth: .infinity).modifier(Reach(high: shown ?? 0, goal: shown ?? 0))
                .modifier(Glass())
            }
        }
    }
    private func measured(_ card: some View) -> some View { card.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { above = $0 } }
    /// A page as tall as it wants to be, whatever the pane is on its way to. It tells the pane, which follows.
    private func sized(_ id: String?, @ViewBuilder _ content: () -> some View) -> some View {
        content().fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                guard tall[id ?? ""] != h else { return }
                let flows = !calm && was != nil && turned.timeIntervalSinceNow > -0.3          // to another page. On the same one it stays with what moves there
                withAnimation(flows ? Self.flow : nil) { tall[id ?? ""] = h; if id == chosen?.id { was = h } }
            }
            .id("\(id ?? "") \(trip)").transition(calm ? Self.swap : Self.slide(id == nil ? -1 : 1))
    }
    private static let flow = Animation.spring(duration: 0.22, bounce: 0.03)
    /// The front page lies to the left, the details to the right.
    private static func slide(_ side: CGFloat) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: Soft(x: 14 * side), identity: Soft()).animation(.easeOut(duration: 0.15).delay(0.02)), removal: .modifier(active: Soft(x: 12 * side), identity: Soft()).animation(.easeOut(duration: 0.05)))
    }
    private func front(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if apps.isEmpty, purse.isEmpty {
                Text(say("Start a session in Claude Code and it shows up here.", "在 Claude Code 中开始会话后，会显示在此处。"))
                    .foregroundStyle(.secondary).padding(Self.edge).frame(maxWidth: .infinity, alignment: .leading).words("empty")
            }
            if !ringed.isEmpty { rings(now).padding(.top, Self.edge - Tile.above).padding(.bottom, Self.edge - Tile.below) }
            if !purse.isEmpty { chips(now).padding(.horizontal, Self.edge).padding(.top, ringed.isEmpty ? Self.edge : 0).padding(.bottom, 12).background(Under(id: .words("purse"), lit: $lit)) }
            if !mute.isEmpty {
                VStack(alignment: .leading, spacing: 0) { if !ringed.isEmpty || !purse.isEmpty { Hairline() }; icons(now).padding(.vertical, 6) }
                    .frame(maxWidth: .infinity, alignment: .leading).background(Under(id: .words("mute"), lit: $lit))
            }
            if let s = step { join(s).padding(.horizontal, Self.edge).padding(.top, mute.isEmpty ? 0 : 4).padding(.bottom, 12).background(Under(id: .words("foot"), lit: $lit)) }
        }
    }
    /// The last lines say what the highlight is on, so they stay in sight.
    private func base(_ now: Date) -> some View {
        VStack(spacing: 0) {
            Hairline()
            foot(now).padding(.horizontal, Self.edge).padding(.top, 10).padding(.bottom, 12)
        }
        .background(Under(id: .words("foot"), lit: $lit))
    }
    private func look(into ask: Ask) {
        let who = store.who(ask), job = who?.jobs.first { $0.id == ask.session }
        close(); door.release(ask); Icons.show(ask, who, job)
    }
    private func card(_ ask: Ask) -> some View {
        let who = store.who(ask), job = who?.jobs.first { $0.id == ask.session }
        return AskCard(ask: ask, agent: who, name: job?.project ?? ask.name ?? ask.folder, more: door.asks.count - 1, answer: { door.answer(ask, $0) }, go: { look(into: ask) }, always: { door.keep(ask) }, marks: (keys.yes?.name, keys.no?.name), pushed: keys.down, lit: lit, settled: door.settled[ask.id]).id(ask.id)
    }

    /// Up to five rings to a row, a short row stays on the left. The highlight sits eight points in, so its corners follow the panel's.
    private func rings(_ now: Date) -> some View {
        let gap: CGFloat = 8, across = CGFloat(max(Rows.fair(ringed.count), 4)), ring: CGFloat = 48
        // Four have room to spare. Five are set so that the outer rings end where everything under them ends.
        let side = across > 4 ? (Self.width - Self.edge * 2 - ring - gap * (across - 1)) / (across - 1) : (Self.width - gap * (across + 1)) / across, brim = across > 4 ? Self.edge - (side - ring) / 2 : gap
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Rows.cut(ringed, by: Rows.fair(ringed.count)).enumerated()), id: \.offset) { _, row in
                HStack(spacing: gap) {
                    ForEach(row) { a in
                        Tile(agent: a, now: now, side: side, queued: queued(a), lit: $lit, press: { press(.agent(a.id)) }, details: { show(a.id) }, before: close)
                    }
                }
            }
        }
        .padding(.horizontal, brim)
    }
    /// No number, no ring: an empty one looks as if something broke. The first icon starts where the line below starts.
    private func icons(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Rows.cut(mute, by: Small.row).enumerated()), id: \.offset) { _, row in
                HStack(spacing: 0) { ForEach(row) { a in Small(agent: a, now: now, lit: $lit, press: { press(.agent(a.id)) }, details: { show(a.id) }, before: close) } }
            }
        }
        .padding(.leading, Self.edge - (Small.side - Small.icon) / 2)
    }
    /// Always there are the two credits that run out first. Rest the mouse on the cell after them, or go there with the keys, and the others unfold.
    private func unfold() {
        let to = wanted; turn?.cancel(); turn = nil                         // every stay counts from its own start
        guard to != spread else { return }
        guard pointer.byHand else { fold(!to); return }
        let w = DispatchWorkItem { fold(!to) }; turn = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (to ? 0.3 : 0.45), execute: w)          // passing over them is not resting on them
    }
    private func keep() { if purse.count > 3 { kept = true; fold(false) } }
    private func fold(_ away: Bool) { turn?.cancel(); turn = nil; withAnimation(calm || !pointer.byHand ? nil : .smooth(duration: 0.25)) { spread = !away } }          // the keys scroll to where they went, so it must be there at once
    /// The first two only have their say in the line at the bottom, which must not run off while it is read. Once all are out, they and what lies below keep them out: a button there would slip away from under the mouse.
    private var wanted: Bool {
        guard purse.count > 3 else { return false }
        return switch lit {
        case .words("spare"): true
        case .credit(let id) where purse.dropFirst(2).contains { $0.id == id }: true
        case .credit, .words("purse"), .words("mute"), .step, .more, .words("foot"): spread
        case .agent(let id) where mute.contains { $0.id == id }: spread
        default: kept
        }
    }
    private var folded: Bool { purse.count > 3 && !spread && !voice }
    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.16).delay(0.07)), removal: .opacity.animation(.easeOut(duration: 0.08)))
    /// Out in full they take four rows at most, and half of the next to show that it goes on. More would push the lines at the bottom off the screen.
    @ViewBuilder private func chips(_ now: Date) -> some View {
        if purse.count > 12 { Slide(height: folded ? 40 : 212) { grid(now) } } else { grid(now) }
    }
    /// Three leftover credits to a row, soonest first. They are for looking. Only a click on the third does something: it keeps them out.
    private func grid(_ now: Date) -> some View {
        let gap: CGFloat = 8, side = (Self.width - Self.edge * 2 - gap * 2) / 3
        let all = Rows.cut(purse, by: 3)
        return VStack(alignment: .leading, spacing: gap) {
            HStack(spacing: gap) {
                ForEach(all[0].prefix(2)) { Chip(credit: $0, now: now, side: side, lit: $lit) }
                if all[0].count > 2 {
                    ZStack {                                                 // one is gone before the other comes, or their words would mix
                        if folded { Spare(count: purse.count - 2, next: all[0][2], now: now, side: side, lit: $lit).accessibilityAction { keep() }.transition(Self.swap) }
                        else { Chip(credit: all[0][2], now: now, side: side, lit: $lit).transition(Self.swap) }
                    }
                }
            }
            if !folded { ForEach(Array(all.dropFirst().enumerated()), id: \.offset) { _, row in HStack(spacing: gap) { ForEach(row) { Chip(credit: $0, now: now, side: side, lit: $lit) } } }.transition(.opacity) }
        }
    }
    private func queued(_ a: Agent) -> Int { door.waiting.filter { $0.agent == a.id }.count }
    private func join(_ s: Join.Step) -> some View {
        Button { press(.step) } label: {
            HStack(spacing: 10) {
                Image(systemName: s == .offer ? "plus.circle.fill" : "exclamationmark.circle.fill").font(.title3).foregroundStyle(s == .offer ? Color.accentColor : .orange).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) { Text(Join.title(s)); Text(Join.detail(s)).font(.subheadline).foregroundStyle(.secondary) }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).opacity(lit == .step ? 0 : 1).frame(width: 20, alignment: .trailing)          // room for the cross
            }.padding(.horizontal, 10).padding(.vertical, 8).background(Wash(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(Lit(id: .step, lit: $lit, corner: 10)).modifier(Heard(id: .step)).accessibilityElement(children: .combine).accessibilityAction(named: say("Not Now", "以后"), later)
        .overlay(alignment: .trailing) {
            if lit == .step { Button(action: later) { Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(.plain).focusable(false).help(say("Not Now", "以后")).padding(.trailing, 2).accessibilityHidden(true) }
        }
    }
    /// Puts off what is still missing, by the cross, by Delete or by VoiceOver.
    private func later() {
        if let step { Join.skip(step) }
        let now = Join.step, next: Spot = now != nil ? .step : mute.last.map { .agent($0.id) } ?? purse.last.map { .credit($0.id) } ?? ringed.last.map { .agent($0.id) } ?? .more
        step = now
        if !pointer.byHand { select(next) } else if now == nil { lit = nil }          // by hand the mouse decides
        hear(next)
    }
    /// Two lines, always the same height, so nothing jumps when the mouse moves on.
    private func foot(_ now: Date) -> some View {
        let w = words(now)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 0) {
                    if let dot = w.dot { Circle().fill(dot == .failed ? .red : .orange).frame(width: 6, height: 6).drawingGroup().padding(.trailing, 6) }          // the same dot as on its ring
                    Text(w.name)
                    if !w.value.isEmpty { Text(w.joint + w.value).monospacedDigit().layoutPriority(1) }
                }
                .font(.system(size: 12, weight: .medium)).frame(height: 16)
                ViewThatFits(in: .horizontal) { ForEach(Array(w.details.enumerated()), id: \.offset) { Text($1) } }
                    .font(.system(size: 11)).foregroundStyle(.secondary).frame(height: 14, alignment: .leading)
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore).accessibilityLabel(Glance.spoken(Glance.idle(crew, now: now))).modifier(Heard(id: .words("foot")))          // every cell has said its own already
            Button { press(.more) } label: { Image(systemName: "ellipsis").fontWeight(.semibold).foregroundStyle(.secondary).frame(width: 24, height: 24) }
                .buttonStyle(Lit(id: .more, lit: $lit, corner: 12)).modifier(Heard(id: .more)).accessibilityLabel(say("Options", "选项"))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Options.shared.under = $0 }
                .padding(.trailing, -5)                                      // the dots end where the cells end, the button reaches past them
        }
    }
    private func words(_ now: Date) -> Words {
        if case .agent(let id) = lit, let a = apps.first(where: { $0.id == id }) { return Glance.of(a, queued: queued(a), now: now) }
        if case .credit(let id) = lit, let c = purse.first(where: { $0.id == id }) { return Glance.of(c, now: now) }
        return Glance.idle(crew, now: now)
    }
    private func show(_ id: String) { let byHand = lit == nil || pointer.byHand; go(id); if !byHand { select(.back) }; hear(.back) }

    // MARK: getting around

    /// The question on the card, until it is answered.
    private var open: Ask? { door.asks.first.flatMap { door.settled[$0.id] == nil ? $0 : nil } }
    /// Everything the arrow keys can reach, row by row as it lies on the page. They stop only where there is something to do or to say.
    private var rows: [[Spot]] {
        let card: [[Spot]] = open == nil ? [] : [[.no, .yes]]
        guard let a = chosen else {
            let rings: [[Spot]] = Rows.cut(ringed.map { .agent($0.id) }, by: Rows.fair(ringed.count)), credits: [[Spot]] = Rows.cut(purse.map { .credit($0.id) }, by: 3), icons: [[Spot]] = Rows.cut(mute.map { .agent($0.id) }, by: Small.row)
            let last: [[Spot]] = step == nil ? [[.more]] : [[.step], [.more]]
            return [card, rings, credits, icons, last].flatMap { $0 }
        }
        let jobs = a.jobs.map { j in (Icons.place(of: j, by: a) == nil ? [] : [Spot.job(a.id, j.id)]) + (j.state == .working ? [] : [.drop(a.id, j.id)]) }.filter { !$0.isEmpty }
        return card + (beside == nil ? [[.back]] : []) + jobs + door.waiting.filter { $0.agent == a.id }.prefix(4).map { [.now($0.id)] } + (Icons.app(of: a) == nil ? [] : [[.app(a.id)]])
    }
    private var spots: [Spot] { rows.flatMap { $0 } }
    /// And what the mouse can lie on: also the lines that open nothing, and the room around the credits, but none that is folded away.
    private var ground: [Spot] {
        let away = folded ? purse.dropFirst(2).map { Spot.credit($0.id) } : []
        return spots.filter { !away.contains($0) } + (chosen?.jobs.map { .words("job:\($0.id)") } ?? [.words("purse"), .words("mute"), .words("foot")] + (folded ? [.words("spare")] : []))
    }
    /// Tab goes through everything, the arrows go where they point. Left with nothing there leaves the detail page.
    private func move(_ k: KeyPress) -> KeyPress.Result {
        let all = spots, back = k.key == Self.backTab || (k.key == .tab && k.modifiers.contains(.shift))
        down = k.key == .downArrow || (k.key == .tab && !back)
        guard let lit, let at = all.firstIndex(of: lit) else {
            if k.key == .leftArrow, chosen != nil { press(.back) } else { select(k.key == .upArrow || back ? all.last : all.first) }
            return .handled
        }
        switch k.key {
        case .leftArrow: if let to = Rows.step(from: lit, in: rows, dx: -1) { select(to) } else if chosen != nil { press(.back) }
        case .rightArrow: Rows.step(from: lit, in: rows, dx: 1).map(select)
        case .upArrow: Rows.step(from: lit, in: rows, dy: -1, column: lit == .more || lit == .step ? .max : nil).map(select)          // back to where most came down from, the last cell
        case .downArrow: Rows.step(from: lit, in: rows, dy: 1).map(select)
        default: select(all[min(max(at + (back ? -1 : 1), 0), all.count - 1)])
        }
        return .handled
    }
    private func follow(_ reader: ScrollViewProxy) {
        guard let lit, lit != .no, lit != .yes else { return }                // the card lies on its own, and what scrolls below it is none of its business
        let first = rows.first { !$0.contains(.no) } ?? []
        var end: UnitPoint?
        if lit == .back { end = .top } else if case .app = lit { end = .bottom }          // these two lie still, and the rest shows the end next to them, so the keys get to see all of it
        else if chosen == nil { end = down && lit == spots.last ? .bottom : !down && first.contains(lit) ? .top : nil }
        withAnimation(calm ? nil : .smooth(duration: 0.2)) {
            if let end { reader.scrollTo("page", anchor: end) } else { reader.scrollTo(lit, anchor: .center) }          // clear of the fades
        }
    }
    private func select(_ spot: Spot?) { lit = spot; if voice { heard = spot }; byKey += 1; pointer.hold() }
    private func press(_ spot: Spot) {
        switch spot {
        case .no: break                                                      // held, not pressed
        case .yes: if let ask = open, !ask.firm { look(into: ask) }          // when it can be allowed here, the button hears the key itself
        case .more: DispatchQueue.main.async { Options.shared.show(before: close); focused = true }
        case .agent(let id):
            guard let a = store.agents.first(where: { $0.id == id }) else { return }
            if chosen != nil { return }
            func place(_ s: Job.State) -> Job? { a.jobs.first { $0.state == s && Icons.place(of: $0, by: a) != nil } }
            if let j = place(.asking) ?? place(.failed) { close(); Icons.open(a, for: j) }          // where it needs you, which may be a terminal
            else if Icons.app(of: a) != nil { close(); if a.id == Page.id { store.page.offer() }; Icons.open(a) }
            else { show(id) }                                                // no app to open: the detail page is still a way in
        case .credit, .words: break                                          // for looking, not pressing
        case .back where beside != nil: close()
        case .back: let was = inside, byHand = pointer.byHand; go(nil); if !byHand { select(was.map(Spot.agent)) }; hear(was.map(Spot.agent))
        case .now(let id): leave(spot); door.waiting.first { $0.id == id }.map(door.start)
        case .step: close(); if let step { DispatchQueue.main.async { Join.go(step) } }
        case .app(let id): close(); store.agents.first { $0.id == id }.map { Icons.open($0) }
        case .drop(let id, let j):
            leave(spot, with: .job(id, j))
            store.agents.first { $0.id == id }?.jobs.first { $0.id == j }.map(store.dismiss)
        case .job(let id, let j):
            guard let a = store.agents.first(where: { $0.id == id }), let job = a.jobs.first(where: { $0.id == j }), Icons.place(of: job, by: a) != nil else { return }
            close(); Icons.open(a, for: job)
        }
    }
    /// The line that was just pressed goes away, so the keys carry on from the one above it. By hand the mouse decides.
    private func leave(_ spot: Spot, with own: Spot? = nil) {
        let next = spots.prefix { $0 != spot }.last { $0 != own } ?? (beside == nil ? .back : .words("head"))
        if !pointer.byHand { select(next) }; hear(next)
    }
    private func hear(_ spot: Spot?) { if voice { DispatchQueue.main.async { heard = spot } } }          // once the new page is there. Without VoiceOver it would light up a cell nobody pointed at
    private var voice: Bool { NSWorkspace.shared.isVoiceOverEnabled }
    private func go(_ id: String?) {
        was = pane; turned = Date()
        withAnimation(calm ? nil : Self.flow) { inside = id; trip += 1 }
    }
}

func tell(_ s: Job.State) -> String { s == .asking ? say("Waiting for you", "等待回复") : s == .failed ? say("Failed", "失败") : say("Running", "正在运行") }
func tell(_ mood: Agent.Mood, _ n: Int) -> String {
    switch mood {
    case .waiting: say("\(n) waiting", "\(n) 项等待回复")
    case .failed: say("\(n) failed", "\(n) 项失败")
    case .running: say("\(n) running", "\(n) 项正在运行")
    case .quiet: say("All quiet", "全部空闲")
    }
}

/// The system's glass where there is some, the material of its own popovers before that.
struct Glass: ViewModifier {
    var corner = Panel.corner
    var lifted = false                                                    // hangs alone on the desktop, where the glass itself throws no shadow and white swallows its edge
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        if #available(macOS 26, *) {
            content.clipShape(shape).glassEffect(.regular, in: shape).background { if lifted { shade(shape, 0.09, 18, 8) } }          // it brings its own edge
        }
        else {
            content.clipShape(shape).background(Popover(corner: corner)).overlay(shape.strokeBorder(.primary.opacity(0.13), lineWidth: 0.5))
                .background { shade(shape, 0.25, 12, 5) }
        }
    }
    /// The shadow alone, nothing under the panel.
    private func shade(_ shape: RoundedRectangle, _ dark: Double, _ radius: CGFloat, _ y: CGFloat) -> some View {
        shape.fill(.black).shadow(color: .black.opacity(dark), radius: radius, y: y).mask { Rectangle().padding(-Panel.margin).overlay { shape.blendMode(.destinationOut) }.compositingGroup() }
    }
}
/// A page that comes or goes. Out of focus, so two of them never look like words printed twice.
struct Soft: ViewModifier {
    var x: CGFloat?
    func body(content: Content) -> some View { content.blur(radius: x == nil ? 0 : 3).opacity(x == nil ? 1 : 0).offset(x: x ?? 0) }
}
/// All the glass of the panel. Glass cannot sample other glass, so the panes share what they sample.
struct Pool<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { if #available(macOS 26, *) { GlassEffectContainer(spacing: 0) { content } } else { content } }
}
/// Blurs what is behind the window. SwiftUI's own materials only blur what is inside it.
struct Popover: NSViewRepresentable {
    let corner: CGFloat
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView(); v.material = .popover; v.blendingMode = .behindWindow; v.state = .active
        let side = corner * 2 + 1, mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { [corner] r in NSColor.black.setFill(); NSBezierPath(roundedRect: r, xRadius: corner, yRadius: corner).fill(); return true }
        mask.capInsets = NSEdgeInsets(top: corner, left: corner, bottom: corner, right: corner); mask.resizingMode = .stretch; v.maskImage = mask
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
/// Between two kinds of things. One pixel, hardly there.
struct Hairline: View { var inset = Panel.edge; var body: some View { Rectangle().fill(Wash(0.14)).frame(height: 0.5).padding(.horizontal, inset).accessibilityHidden(true) } }

/// Which cell is lit while the mouse has the say. It looks at what lies under the mouse now, and no cell counts who came and went, so a new page, a scroll or a cross on top of its row cannot leave the highlight wrong.
@MainActor final class Pointer {
    var spots: Set<Spot> = []                                             // what is on the page, without what is still fading out
    private var rest: NSPoint?                                            // where the mouse lay when the keys took over. Until it moves, the highlight is theirs
    private let cells = NSHashTable<Under.Sense>.weakObjects()
    nonisolated(unsafe) private var press: Any?
    var presses: Binding<Int>?                                            // counted once the highlight is right. A closure here would keep the panel, and with it this, for good
    init() {
        press = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] e in          // a click and a turn of the wheel are the mouse's, moved or not
            guard let self, let window = cells.allObjects.first?.window, e.window === window else { return e }          // a menu may lie on top
            if e.momentumPhase == [] || e.type != .scrollWheel { rest = nil }          // what still rolls after the fingers left is not
            if e.type == .scrollWheel { DispatchQueue.main.async { self.look() } } else { look() }          // the page moves after this
            if e.type == .leftMouseDown { presses?.wrappedValue += 1 }
            return e
        }
    }
    deinit { press.map(NSEvent.removeMonitor) }

    var byHand: Bool { rest == nil }
    func hold() { rest = NSEvent.mouseLocation }
    func add(_ cell: Under.Sense) { cells.add(cell) }
    /// Of cells on top of each other the smallest wins.
    func look() {
        let at = NSEvent.mouseLocation, all = cells.allObjects
        guard at != rest, let lit = all.first?.lit else { return }          // the page moved, not the mouse
        rest = nil
        let on = all.filter { spots.contains($0.id) && $0.covers(at) }.min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }?.id
        if lit.wrappedValue != on { lit.wrappedValue = on }
    }
}

/// Plain black or white. The primary colour is mixed into the glass, which leaves hardly a third of it.
struct Wash: ShapeStyle {
    let part: Double, light: Double
    init(_ part: Double, light: Double? = nil) { self.part = part; self.light = light ?? part }
    init(black: Double) { part = -black; light = black }                  // black in both
    func resolve(in e: EnvironmentValues) -> Color { part < 0 ? .black.opacity(-part) : e.colorScheme == .dark ? .white.opacity(part) : .black.opacity(light) }
}
/// The highlight every clickable thing shares.
struct Lit: ButtonStyle {
    let id: Spot
    @Binding var lit: Spot?
    var corner: CGFloat = 20
    @Environment(\.accessibilityReduceMotion) private var calm
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Wash(configuration.isPressed ? 0.18 : lit == id ? 0.11 : 0), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .scaleEffect(configuration.isPressed && !calm ? 0.98 : 1).animation(.spring(duration: 0.17, bounce: 0.08), value: configuration.isPressed)          // gives a little, and comes back
            .contentShape(Rectangle()).background(Under(id: id, lit: $lit))
    }
}
/// Lights up under the mouse, also while another app is in front, which it always is: opening the panel does not make us the active app.
struct Under: NSViewRepresentable {
    let id: Spot
    @Binding var lit: Spot?
    @Environment(\.pointer) private var pointer
    func makeNSView(context: Context) -> Sense { Sense(id: id, lit: $lit) }
    func updateNSView(_ v: Sense, context: Context) { v.id = id; v.lit = $lit; v.pointer = pointer; pointer?.add(v) }
    final class Sense: NSView {
        var id: Spot, lit: Binding<Spot?>
        weak var pointer: Pointer?
        init(id: Spot, lit: Binding<Spot?>) { self.id = id; self.lit = lit; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        func covers(_ at: NSPoint) -> Bool {
            guard let window else { return false }
            let p = convert(window.convertPoint(fromScreen: at), from: nil)
            return bounds.contains(p) && visibleRect.contains(p)             // not where it is scrolled out of sight
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if trackingAreas.isEmpty { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)) }
        }
        override func mouseEntered(with e: NSEvent) { pointer?.look() }
        override func mouseMoved(with e: NSEvent) { pointer?.look() }
        override func mouseExited(with e: NSEvent) { pointer?.look() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }
}

/// Gives a cell its name, for scrolling to it and so VoiceOver's cursor follows the arrow keys. The page keeps the keyboard, also after a click and with Keyboard Navigation on.
struct Heard: ViewModifier {
    let id: Spot
    @Environment(\.heard) private var heard
    func body(content: Content) -> some View { if let heard { content.id(id).focusable(false).accessibilityFocused(heard, equals: id) } else { content.id(id).focusable(false) } }
}
extension View {
    /// One stop for VoiceOver with nothing to press, so Return there does not press what it was on before.
    func words(_ id: String) -> some View { modifier(Heard(id: .words(id))) }
}
extension EnvironmentValues { @Entry var heard: AccessibilityFocusState<Spot?>.Binding? = nil; @Entry var pointer: Pointer? = nil }

/// What is left, as a ring around the app's icon, the way the Batteries widget shows a device. Paler when the reading is hours old. A hairline when nobody can say, and then the icon is dimmed while its app is closed.
struct Ring: View {
    let agent: Agent, now: Date
    var side: CGFloat = 48, line: CGFloat = 3.5, icon: CGFloat = 24
    var dot: Color?, sign: String?                                         // the sign is for whoever cannot go by colour
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let left = agent.isOver(at: now) ? nil : agent.left, size: CGFloat = sign == nil ? 8 : 12
        let at = side / 2 + (side - line) / 2 * CGFloat(0.5).squareRoot()          // on the ring itself, half past one
        ZStack {
            ZStack {
                if let left {
                    Circle().inset(by: line / 2).stroke(.primary.opacity(scheme == .dark ? 0.19 : 0.12), lineWidth: line)
                    Circle().inset(by: line / 2).trim(from: 0, to: left).stroke(agent.isLow(at: now) ? AnyShapeStyle(.red) : AnyShapeStyle(.primary.opacity(agent.isStale(at: now) ? 0.42 : 0.85)), style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
                } else { Circle().inset(by: line / 2).stroke(.primary.opacity(scheme == .dark ? 0.24 : 0.18), lineWidth: 1) }
                if let dot {
                    Circle().frame(width: size + 4, height: size + 4).position(x: at, y: side - at).blendMode(.destinationOut)          // two points of nothing around it
                    Circle().fill(dot).frame(width: size, height: size).position(x: at, y: side - at)
                    if let sign { Image(systemName: sign).font(.system(size: 7, weight: .black)).foregroundStyle(.white).position(x: at, y: side - at) }
                }
            }
            .frame(width: side, height: side).drawingGroup()                // flattened, or the glass would tint the colours
            Group {
                if let i = Icons.of(agent) { Face(icon: i, side: icon) }
                else if !agent.credits.isEmpty { Image(systemName: "gift.fill").font(.system(size: icon * 0.7)).foregroundStyle(.secondary) }
                else { Text(agent.name.prefix(1)).font(.system(size: icon * 0.7, weight: .semibold)).foregroundStyle(.secondary) }
            }
            .frame(width: icon, height: icon).opacity(left == nil && agent.open == false && agent.jobs.isEmpty ? 0.45 : 1)
        }
        .frame(width: side, height: side).accessibilityHidden(true)
    }
}

/// An app's icon by itself, without the margin and the shadow macOS leaves around it. Only the usual rounded square gets a clean edge; a round icon, or one that fills its picture, keeps its own.
struct Face: View {
    let icon: NSImage, side: CGFloat
    var body: some View {
        let image = Image(nsImage: icon).resizable().interpolation(.high)
        let whole = side * 1024 / 824, shape = RoundedRectangle(cornerRadius: side * 0.235, style: .continuous)
        switch Icons.cut(icon) {
        case .square: image.frame(width: whole, height: whole).frame(width: side, height: side).clipShape(shape).overlay(shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
        case .free: image.frame(width: whole, height: whole).frame(width: side, height: side)
        case .full: image.frame(width: side, height: side)
        }
    }
}

/// One agent, one cell: a ring, an icon, a percentage. The name waits in the line below.
struct Tile: View {
    static let above: CGFloat = 8, below: CGFloat = 3                      // the highlight's room above the ring and below the number
    let agent: Agent, now: Date, side: CGFloat, queued: Int
    @Binding var lit: Spot?
    let press: () -> Void, details: () -> Void
    var before: () -> Void = {}                                            // puts the panel away, for what opens a window of its own
    @Environment(\.accessibilityDifferentiateWithoutColor) private var plain
    private var number: String? { agent.share(at: now) }
    var body: some View {
        let (dot, sign): (Color?, String?) = agent.asking > 0 ? (.orange, "questionmark") : agent.failed > 0 ? (.red, "xmark") : agent.working > 0 ? (.green, "play.fill") : (nil, nil)
        Button(action: press) {
            VStack(spacing: 5) {
                Ring(agent: agent, now: now, dot: dot, sign: plain ? sign : nil)
                Text(agent.caption(at: now)).font(.system(size: number == nil && chinese ? 11 : 12, weight: number == nil ? .medium : .semibold).monospacedDigit()).lineLimit(1).frame(height: 15)
                    .foregroundStyle(number == nil ? AnyShapeStyle(.secondary) : agent.isLow(at: now) ? AnyShapeStyle(.red) : agent.isStale(at: now) ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            }
            .padding(.top, Self.above).padding(.bottom, Self.below).frame(width: side)
        }
        .buttonStyle(Lit(id: .agent(agent.id), lit: $lit, corner: Panel.corner - 8))
        .contextMenu { Button(say("Details", "详细信息"), action: details).keyboardShortcut("i"); Page.menu(agent, before: before); Rooms.menu(agent, before: before) }
        .accessibilityLabel(Glance.spoken(agent, queued: queued, now: now)).modifier(Heard(id: .agent(agent.id)))
        .accessibilityAction(named: say("Details", "详细信息"), details)
    }
}

/// An app that keeps its allowance to itself: its icon, and the Dock's dot under it while it is open.
struct Small: View {
    static let side: CGFloat = 36, icon: CGFloat = 22, row = 8
    let agent: Agent, now: Date
    @Binding var lit: Spot?
    let press: () -> Void, details: () -> Void
    var before: () -> Void = {}                                            // puts the panel away, for what opens a window of its own
    var body: some View {
        Button(action: press) {
            VStack(spacing: 3) {
                Group { if let i = Icons.of(agent) { Face(icon: i, side: Self.icon) } else { Text(agent.name.prefix(1)).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary) } }.frame(width: Self.icon, height: Self.icon)
                Circle().fill(Wash(agent.open == true ? 0.6 : 0)).frame(width: 4, height: 4)
            }
            .frame(width: Self.side, height: Self.side).offset(y: 0.5)
        }
        .buttonStyle(Lit(id: .agent(agent.id), lit: $lit, corner: 9))
        .contextMenu { Button(say("Details", "详细信息"), action: details).keyboardShortcut("i"); Page.menu(agent, before: before); Rooms.menu(agent, before: before) }
        .accessibilityLabel(Glance.spoken(agent, now: now)).modifier(Heard(id: .agent(agent.id)))
        .accessibilityAction(named: say("Details", "详细信息"), details)
    }
}

/// One above the other, the full width, and as tall as it all wants to be. What is more than `most` stays empty at the bottom, beyond the glass: the part that scrolls gives way for it.
struct Fit: Layout {
    let most: CGFloat
    var gives = 1
    private func highs(_ subs: Subviews, _ wide: CGFloat) -> [CGFloat] { subs.map { $0.sizeThatFits(.init(width: wide, height: nil)).height } }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { let w = proposal.width ?? Panel.width; return CGSize(width: w, height: highs(subviews, w).reduce(0, +)) }
    func placeSubviews(in r: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var all = highs(subviews, r.width), y = r.minY; if all.indices.contains(gives) { all[gives] = max(0, all[gives] - max(0, all.reduce(0, +) - most)) }
        for (v, h) in zip(subviews, all) { v.place(at: CGPoint(x: r.minX, y: y), proposal: .init(width: r.width, height: h)); y += h }
    }
}
/// The part of a page that scrolls when there is more of it than room. It fades out at whichever end goes on.
struct Rolling<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var ends: [CGFloat] = [0, 0]
    @State private var high: CGFloat = .infinity
    @Environment(\.pointer) private var pointer
    var body: some View {
        ScrollView { content.id("page").onGeometryChange(for: [CGFloat].self) { let f = $0.frame(in: .scrollView); return [f.minY, f.maxY] } action: { ends = $0; DispatchQueue.main.async { pointer?.look() } } }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { high = $0 }
            .mask { VStack(spacing: 0) { Panel.fade(-ends[0], min(16, high / 3), from: .top); Color.black; Panel.fade(ends[1] - high, min(22, high / 3), from: .bottom) } }
    }
}
/// The glass on its way to a taller page: what it has not reached yet fades out at its edge instead of being cut in half, and the fade is gone as it arrives.
struct Reach: ViewModifier, Animatable {
    var high: CGFloat
    let goal: CGFloat
    var animatableData: CGFloat { get { high } set { high = newValue } }
    func body(content: Content) -> some View {
        content.frame(height: max(0, high), alignment: .top).mask { VStack(spacing: 0) { Color.black; Panel.fade((goal - high) * 3, 36, from: .bottom) } }
    }
}
/// A window onto something longer. It fades out at whichever end goes on, and starts at the top again when it shrinks.
struct Slide<Content: View>: View {
    let height: CGFloat
    @ViewBuilder let content: Content
    @State private var ends: [CGFloat] = [0, 0]                            // the top and the bottom of what is inside, from the top of the window
    @Environment(\.pointer) private var pointer
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                content.id("inside").onGeometryChange(for: [CGFloat].self) { let f = $0.frame(in: .scrollView); return [f.minY, f.maxY] } action: { ends = $0; DispatchQueue.main.async { pointer?.look() } }          // also while it bounces back, when no wheel turns
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).frame(height: height)
            .mask { VStack(spacing: 0) { fade(-ends[0], from: .top); Color.black; fade(ends[1] - height, from: .bottom) } }
            .onChange(of: height) { was, now in if now < was { reader.scrollTo("inside", anchor: .top) } }
        }
    }
    private func fade(_ more: CGFloat, from edge: UnitPoint) -> some View {
        LinearGradient(colors: [.black.opacity(1 - min(1, max(0, more) / 12)), .black], startPoint: edge, endPoint: edge == .top ? .bottom : .top).frame(height: 12)
    }
}
/// What is left and, as far as there is room, the day it ends. The day may take a shorter form, then the amount a smaller size, before the day goes.
struct Due: View {
    let left: String, days: [String], soon: Bool
    @Environment(\.colorScheme) private var scheme
    private var warm: Color { scheme == .dark ? .orange : Color(red: 0.64, green: 0.25, blue: 0) }          // ten points on a light tile: the usual orange is too pale to read
    var body: some View {
        let ways = days.dropLast().map { ($0, CGFloat(12)) } + days.dropLast().suffix(1).map { ($0, 11) } + [("", 12)]
        ViewThatFits(in: .horizontal) {
            ForEach(Array(ways.enumerated()), id: \.offset) { _, way in             // the first that fits
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(left).font(.system(size: way.1, weight: .semibold).monospacedDigit()).minimumScaleFactor(way.0.isEmpty ? 0.75 : 1)
                    Spacer(minLength: 6)
                    if !way.0.isEmpty { Text(way.0).font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(soon ? AnyShapeStyle(warm) : AnyShapeStyle(.secondary)) }
                    else if soon { Circle().fill(.orange).frame(width: 5, height: 5).drawingGroup().alignmentGuide(.firstTextBaseline) { $0.height + 2 } }          // no room for the day: a dot, and the line below says when
                }
            }
        }
        .frame(height: 15)
    }
}
/// Stands in for the credits that are folded away, and says when the first of them ends.
struct Spare: View {
    let count: Int, next: Credit, now: Date, side: CGFloat
    @Binding var lit: Spot?
    var body: some View {
        let on = lit == .words("spare"), shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 1) {
            Due(left: "+\(count)", days: Glance.days(next, at: now, first: true), soon: Glance.soon(next, at: now))
            HStack(spacing: 0) {
                Text(say("More", "其他额度")).font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(on ? .secondary : .tertiary)
            }
            .frame(height: 13)
        }
        .lineLimit(1).padding(.horizontal, 8).frame(width: side, height: 40, alignment: .leading).contentShape(Rectangle())
        .background(Wash(on ? 0.11 : 0), in: shape)
        .overlay { shape.strokeBorder(Wash(0.10), lineWidth: 0.5) }
        .background(Under(id: .words("spare"), lit: $lit))
        .accessibilityElement(children: .ignore).accessibilityLabel(say("\(count) more credits", "另有 \(count) 笔额度")).accessibilityAddTraits(.isButton)
    }
}

/// One leftover credit. Nothing to press, so it is no button: VoiceOver reads it, and the line below says the rest.
struct Chip: View {
    let credit: Credit, now: Date, side: CGFloat
    @Binding var lit: Spot?
    @Environment(\.colorScheme) private var scheme
    private var id: Spot { .credit(credit.id) }
    var body: some View {
        let on = lit == id, soon = Glance.soon(credit, at: now), dark = scheme == .dark, shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 1) {
            Due(left: credit.left, days: Glance.days(credit, at: now), soon: soon)
            Text(credit.name).font(.system(size: 10)).foregroundStyle(.secondary).allowsTightening(true).minimumScaleFactor(0.9).frame(height: 13)
        }
        .lineLimit(1).padding(.horizontal, 8).frame(width: side, height: 40, alignment: .leading)
        .background(Wash(on ? 0.11 : 0), in: shape).background(dark ? Color.white.opacity(0.08) : .black.opacity(0.04), in: shape)          // lit like the rings
        .background(Under(id: id, lit: $lit))
        .accessibilityElement(children: .ignore).accessibilityLabel(Glance.spoken(credit, now: now)).accessibilityAddTraits(.isStaticText).modifier(Heard(id: id))
    }
}

/// What is left and until when, soonest first.
struct Credits: View {
    let list: [Credit], now: Date
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
            ForEach(list) { c in
                GridRow {
                    Text(c.name).frame(maxWidth: .infinity, alignment: .leading)
                    Text(c.left).monospacedDigit().foregroundStyle(.secondary).gridColumnAlignment(.trailing).layoutPriority(1)
                    Text(c.ends.map { $0 <= now ? say("Expired", "已到期") : day($0, at: now) } ?? "").monospacedDigit().foregroundStyle(.secondary).gridColumnAlignment(.trailing).layoutPriority(1)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(Glance.spoken(c, now: now)).words("credit:\(c.id)")
            }
        }
        .font(.subheadline).lineLimit(1)
    }
}

/// Every limit of a plan, the one that will stop you first in red when it is low.
struct Limits: View {
    let agent: Agent, now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(say("Remaining", "剩余额度")).fontWeight(.semibold).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) { ForEach(agent.limits) { l in
                let share = agent.share(of: l, at: now)
                GridRow {
                    let ways = agent.fate(l, resets: l.resets, at: now)
                    ViewThatFits(in: .horizontal) { ForEach(ways + [""], id: \.self) { way in          // the name is never the one to give way
                        HStack(spacing: 10) { Text(l.name); Spacer(minLength: 0); Text(way.prefix(1).lowercased() + way.dropFirst()).foregroundStyle(.secondary).layoutPriority(1) }
                    } }
                    Text(share.text).accessibilityLabel(share.text == "–" ? say("Outdated", "待更新") : Glance.aloud(share.text)).monospacedDigit().fontWeight(.medium).foregroundStyle(share.low ? AnyShapeStyle(.red) : share.text.hasPrefix("~") || share.text == "–" ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)).gridColumnAlignment(.trailing).layoutPriority(1)
                }
                .accessibilityElement(children: .combine).words("limit:\(l.id)")
            } }
        }
        .font(.subheadline).lineLimit(1)
    }
}

/// One level deeper: what it is doing, where today went, and the way into its app.
struct Detail: View {
    let agent: Agent, now: Date
    var most: CGFloat = .infinity                                         // on a page longer than that the way back and the button stay where they are, and the rest runs between them
    var queue: [Queue.Place] = []
    var alone = false                                                     // no page to go back to
    @Binding var lit: Spot?
    let press: (Spot) -> Void
    @Environment(\.accessibilityDifferentiateWithoutColor) private var plain

    private var head: some View {
        HStack(spacing: 10) {
            if !alone { Image(systemName: "chevron.backward").fontWeight(.semibold).foregroundStyle(.secondary) }
            Ring(agent: agent, now: now, side: 32, line: 3, icon: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(agent.name).font(.headline)
                if let l = line { Text(l).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Panel.edge - 8).frame(minHeight: 46)
    }
    var body: some View {
        Fit(most: most) {
            Group { if alone { head.accessibilityElement(children: .combine).modifier(Heard(id: .words("head"))) } else { Button { press(.back) } label: { head }.buttonStyle(Lit(id: .back, lit: $lit, corner: Panel.corner - 8)).modifier(Heard(id: .back)).accessibilityLabel("\(say("Back", "返回"))\(say(", ", "，"))\(agent.name)\(line.map { say(", ", "，") + $0 } ?? "")") } }.padding([.horizontal, .top], 8).padding(.bottom, 6)

            Rolling { VStack(alignment: .leading, spacing: 10) {
                if !agent.jobs.isEmpty {
                    TimelineView(.periodic(from: .now, by: agent.jobs.contains { $0.since.timeIntervalSinceNow > -60 } && !NSWorkspace.shared.isVoiceOverEnabled ? 1 : 10)) { t in
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(agent.jobs) { j in
                                let voice = NSWorkspace.shared.isVoiceOverEnabled, row = Icons.place(of: j, by: agent) == nil ? nil : Spot.job(agent.id, j.id), spot = row ?? .words("job:\(j.id)")
                                let drop = j.state != .working && (voice || lit == spot || lit == .drop(agent.id, j.id))
                                let line = job(j, t.date, bare: drop && !voice).padding(.trailing, drop && voice ? 20 : 0)          // VoiceOver keeps both, side by side
                                ZStack(alignment: .topTrailing) {
                                    if let row { Button { press(row) } label: { line.padding(.horizontal, 8).padding(.vertical, 4) }.buttonStyle(Lit(id: row, lit: $lit, corner: 10)).modifier(Heard(id: row)).padding(.horizontal, -8).padding(.vertical, -4) }
                                    else { line.words("job:\(j.id)") }          // nothing to open
                                    if j.state != .working {          // for a question nobody will answer: takes the place of the time when you point at it
                                        Button { press(.drop(agent.id, j.id)) } label: { Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 24, height: 24) }
                                            .buttonStyle(Lit(id: .drop(agent.id, j.id), lit: $lit, corner: 12)).help(say("Dismiss", "忽略")).accessibilityLabel(say("Dismiss \(j.project)", "忽略 \(j.project)")).modifier(Heard(id: .drop(agent.id, j.id))).offset(x: 6, y: -4).opacity(drop ? 1 : 0).allowsHitTesting(drop)
                                    }
                                }
                                .background(Under(id: spot, lit: $lit).padding(.horizontal, -8).padding(.vertical, -4))          // as far as the cross reaches, and up to the next one
                            }
                        }
                    }
                }
                if !queue.isEmpty {
                    if !agent.jobs.isEmpty { Hairline(inset: 0) }
                    VStack(alignment: .leading, spacing: 7) {
                        Text(say("Queued", "排队中")).font(.subheadline).fontWeight(.semibold).foregroundStyle(.secondary)
                        ForEach(queue.prefix(4)) { p in
                            let project = agent.jobs.first { $0.id == p.session }?.project ?? p.folder
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(project).lineLimit(1)
                                    Text(String(p.what.prefix(120))).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                                }
                                .accessibilityElement(children: .combine).words("queue:\(p.id)")
                                Spacer(minLength: 4)
                                Button { press(.now(p.id)) } label: { Text(say("Run Now", "立即运行")).font(.caption.weight(.medium)).padding(.horizontal, 8).frame(height: 20).background(Wash(0.12), in: Capsule()) }
                                    .buttonStyle(Lit(id: .now(p.id), lit: $lit, corner: 10)).fixedSize().help(say("Starts it without waiting for its turn", "不再等待，立即运行")).accessibilityLabel(say("Run now: \(p.what), \(project)", "立即运行：\(project)，\(p.what)")).modifier(Heard(id: .now(p.id)))
                            }
                        }
                        if queue.count > 4 { Text(say("\(queue.count - 4) more", "另有 \(queue.count - 4) 项")).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                if !agent.credits.isEmpty { Credits(list: agent.credits, now: now) }
                else if agent.jobs.isEmpty && agent.today.isEmpty && queue.isEmpty && agent.tokens == nil && agent.limits.count < 2 { Text(agent.blind ? agent.open == false ? say("It isn’t open.", "此 App 未打开。") : say("It’s open, but doesn’t share what it’s doing.", "此 App 已打开，但未提供任务进度。") : say("Nothing running, nothing used today.", "当前空闲，今天尚未使用。")).foregroundStyle(.secondary).words("idle") }
                if agent.limits.count > 1 {
                    if !agent.jobs.isEmpty || !queue.isEmpty { Hairline(inset: 0) }
                    Limits(agent: agent, now: now)
                }
                if !agent.today.isEmpty || agent.tokens != nil {
                    if !agent.jobs.isEmpty || !queue.isEmpty || agent.limits.count > 1 { Hairline(inset: 0) }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text(say("Today’s Usage", "今日用量")).fontWeight(.semibold).foregroundStyle(.secondary); Spacer(minLength: 8); if let t = agent.tokens { Text(say("\(amount(t)) tokens", "\(amount(t)) Token")).monospacedDigit().foregroundStyle(.secondary) } }.accessibilityElement(children: .combine).words("today")
                        ForEach(top) { s in pair(s.name, s.part < 0.01 ? "<1%" : percent(s.part)).accessibilityElement(children: .combine).words("share:\(s.name)") }
                    }
                    .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Panel.edge).padding(.top, 4).padding(.bottom, Icons.app(of: agent) == nil ? Panel.edge : 4) }          // four for the highlight of the last line

            if let url = Icons.app(of: agent) {
                let name = Icons.name(url)
                Button { press(.app(agent.id)) } label: { Text(say("Open \(name)", "打开 \(name)")).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32).background(Wash(0.13, light: 0.07), in: Capsule()) }
                    .buttonStyle(Lit(id: .app(agent.id), lit: $lit, corner: 16)).modifier(Heard(id: .app(agent.id))).padding(.horizontal, Panel.brim).padding(.top, 12).padding(.bottom, Panel.brim)
            }
        }
    }

    private var line: String? {
        let read = agent.read.map { say(", updated \(back($0, now))", "，\(back($0, now))更新") } ?? ""
        if agent.isOver(at: now) { return say("Outdated", "待更新") + read }
        guard let a = agent.allowance(at: now) else { return nil }
        if agent.isStale(at: now) { return a + read }
        if agent.limits.count > 1, let t = agent.tightest { return say("\(t.name), \(a)", t.name + (t.name.last?.isASCII == true ? " " : "") + a) }          // when it resets stands below, beside the others
        return agent.fate(agent.tightest, resets: agent.resets, at: now).first.map { a + say(", " + $0.prefix(1).lowercased() + $0.dropFirst(), "，" + $0) } ?? a
    }
    private func job(_ j: Job, _ now: Date, bare: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline) { Text(j.project).lineLimit(1); Spacer(minLength: 8); Text(bare ? "" : ago(j.since, now)).font(.callout).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).layoutPriority(1) }
            HStack(spacing: 5) {
                let colour: Color = j.state == .asking ? .orange : j.state == .failed ? .red : .green          // as on the rings
                if plain { Image(systemName: j.state == .asking ? "questionmark.circle.fill" : j.state == .failed ? "xmark.circle.fill" : "play.circle.fill").foregroundStyle(colour) }
                else { Circle().fill(colour).frame(width: 6, height: 6).drawingGroup() }
                Text(j.step + Icons.whereabouts(j))
            }
                .font(.subheadline).foregroundStyle(j.state == .working ? .secondary : .primary).lineLimit(1).truncationMode(.middle)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel([j.project, j.step + Icons.whereabouts(j), ago(j.since, now)].joined(separator: say(", ", "，"))).accessibilityValue(j.state == .working || j.step.contains(tell(j.state)) ? "" : tell(j.state))
    }
    private func pair(_ name: String, _ value: String) -> some View {
        HStack { Text(name).lineLimit(1); Spacer(minLength: 8); Text(value).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).layoutPriority(1) }
    }
    private var top: [Share] {
        let rest = agent.today.dropFirst(4).reduce(0) { $0 + $1.part }
        return agent.today.prefix(4) + (rest > 0.005 ? [Share(say("Other", "其他"), rest)] : [])
    }
}

/// The few things behind the button in the panel and nowhere else: a right click opens the panel too, as it does for the system's own icons.
final class Options: NSObject {
    static let shared = Options()
    private var close: () -> Void = {}
    var under = CGRect.zero                                                // the button, counted from the top of the window
    /// Opens right below the button, or right above it where the screen ends first: never cut off, never scrolling. Then hands the keyboard back to the panel.
    func show(before close: @escaping () -> Void) {
        guard let w = NSApp.windows.first(where: { $0 is PanelWindow && $0.isVisible }) else { return }
        self.close = close
        let m = menu, room = (w.screen ?? NSScreen.main)?.visibleFrame ?? w.frame
        let top = Rows.hang(under: w.frame.maxY - under.maxY - 4, over: w.frame.maxY - under.minY + 4, height: m.size.height, floor: room.minY + 4, ceiling: room.maxY)
        m.popUp(positioning: nil, at: NSPoint(x: w.frame.minX + under.minX, y: top), in: nil)
        if w.isVisible { w.makeKey() }
    }
    var menu: NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ act: Selector, on: Bool = false) -> NSMenuItem { let i = m.addItem(withTitle: title, action: act, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; return i }
        // Only what changes from hour to hour, and what waits for a decision. All that is set once is in the settings.
        if Join.step == nil, let left = Join.left, left != .offer || !Switch.allCases.contains(where: { $0.here && $0.on }) { _ = add(left == .offer ? say("Connect All…", "全部连接…") : say("Trust Crewbar in Codex…", "在 Codex 中信任 Crewbar…"), #selector(join)); m.addItem(.separator()) }
        if Switch.allCases.contains(where: { $0.here && $0.on }) {          // nothing is approved here: then there is nothing to pause or to allow
            let quiet = Quiet.until, until = Pass.until
            _ = quiet > Date() ? add(say("Paused Until \(when(quiet))", "已暂停至 \(when(quiet))"), #selector(hush), on: true) : add(say("Pause for 1 Hour", "暂停 1 小时"), #selector(hush))
            if Pass.on(until: until) { _ = add(say("Allowing Automatically Until \(when(until))", "自动允许至 \(when(until))"), #selector(pass), on: true) }          // one row while it runs, and a click ends it, as with the pause
            else {
                let i = m.addItem(withTitle: say("Allow Automatically", "自动允许"), action: nil, keyEquivalent: ""), sub = NSMenu()
                for s in Pass.spans { let j = sub.addItem(withTitle: Pass.name(s), action: #selector(pass), keyEquivalent: ""); j.target = self; j.representedObject = s }
                sub.addItem(.separator())
                sub.addItem(withTitle: say("Orange ones and pushes are still asked", "橙色的和推送代码照常问你"), action: nil, keyEquivalent: "")          // no action: it stands there grey, to be read
                i.submenu = sub
            }
            m.addItem(.separator())
        }
        if delegate.store.refused { _ = add(say("Notification Settings…", "通知设置…"), #selector(settings)) }
        delegate.store.notes?.look()
        _ = add("Token Hunter…", #selector(tokens))
        _ = add(say("Activity…", "活动记录…"), #selector(record))
        m.addItem(.separator())
        add(say("Settings…", "设置…"), #selector(options)).keyEquivalent = ","
        m.addItem(withTitle: say("Quit Crewbar", "退出 Crewbar"), action: #selector(NSApplication.terminate), keyEquivalent: "q")
        return m
    }
    @objc func options() { close(); Settings.show() }
    @objc private func tokens() { close(); Settings.offers() }
    @objc private func record() { close(); Settings.record() }
    @objc func settings() { close(); NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) }
    @objc private func pass(_ i: NSMenuItem) { Pass.until = (i.representedObject as? TimeInterval).map { Date() + $0 } ?? .distantPast }
    @objc private func hush() { Quiet.until = Quiet.until > Date() ? .distantPast : Date() + 3600 }
    @objc private func join() { close(); Join.left.map(Join.go) }
}

/// The button on the right answers here: a yes, or leaving it to Codex, which may come to the same.
extension Ask { var firm: Bool { way != .there || agent == "codex" } }
