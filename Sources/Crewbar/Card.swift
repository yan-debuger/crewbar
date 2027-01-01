import CrewbarCore
import SwiftUI

/// The one thing somebody needs from you: all of it, and a yes or a no.
struct AskCard: View {
    let ask: Ask, agent: Agent?, name: String, more: Int
    let answer: (Bool) -> Void, go: () -> Void
    var always: (() -> Void)?                                             // asked less from now on, and you would rather not
    var later: (() -> Void)?
    var hints = false                                                     // show the shortcuts that always work
    var marks: (yes: String?, no: String?)                                // your own, on the buttons they press
    var awake = true                                                      // and whether they count right now
    var pushed: Spot?                                                     // the keys that stand for this button are down
    var lit: Spot?                                                        // the button the arrow keys are on
    var settled: Door.Answer?                                             // the only place an answer is kept, so a card drawn anew still shows it
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }

    private var who: String { agent?.name ?? (ask.agent == "script" ? say("A script", "脚本") : ask.agent) }          // never under a name it gave itself
    private var wants: String {
        let what = part.map { say("use \($0.name)", "使用“\($0.name)”") } ?? Gist.line(ask)          // what it comes down to, when that is certain. The command itself always stands below
        return say("\(who) wants to \(what)", "\(who) 想要\(what)").replacingOccurrences(of: "/", with: "/\u{2060}")          // a path stays in one piece as long as it can
    }
    private var part: (name: String, from: String)? { if case .other(let t) = ask.kind { Gist.tool(t) } else { nil } }
    /// The folder says it already when the project is named after it.
    private var named: Bool { ask.kind == .command && (ask.place as NSString).lastPathComponent == name }
    /// When we hang up, Claude Code asks for itself. Codex looks at the request on its own and may go ahead, so it is only let go in the panel, in so many words.
    private var alone: Bool { ask.agent == "codex" }
    private var last: Bool { alone && later == nil }
    /// What to look out for before this yes, in a line.
    private var note: String? {
        switch ask.care {
        case .grave:
            switch ask.harm {
            case .unseen: say("This runs something that isn’t shown here.", "会运行这里看不到的内容。")
            case .root: say("This runs as an administrator.", "会以管理员身份运行。")
            default: say("This can’t be undone.", "此操作无法撤销。")
            }
        case .secret: say("This may read passwords or keys.", "可能会读取密码或密钥。")
        case .hidden: say("It has invisible characters, marked here.", "含有看不见的字符，已在这里标出。")
        case .unknown: say("Crewbar can’t tell what this will do. Read it before you allow it.", "Crewbar 无法判断这项操作，请看清再允许。")
        case .linked: say("It contains a link that leads out of this folder.", "其中包含指向此文件夹以外的链接。")
        case .more: say("It comes with more options, listed here.", "带有额外的选项，已一并列出。")
        case .long: say("This is long. Read to the end before you allow it.", "内容较长，请看完再允许。")
        case .outside: say("The file is outside this folder.", "文件不在此文件夹内。")
        case .dot:
            ask.sort != "edit" ? say("This copies onto something hidden, or brings hidden files along.", "会复制到隐藏的位置，或把隐藏文件一起带过去。") : hidden
        case .away: say("It reaches outside this folder.", "会用到此文件夹以外的位置。")
        case .tool: say("Crewbar doesn’t know this tool. Read it before you allow it.", "Crewbar 不认识这个工具，请看清再允许。")
        case .bait: say("This folder is set up to look like a Git repository. Git would run the commands in its settings.", "这个文件夹伪装成了 Git 仓库，Git 会执行它设置里写的命令。")
        case .unboxed, nil: nil
        }
    }
    /// A hidden file to be changed: whether it is in this folder, and whether the file is hidden or a folder on the way to it.
    private var hidden: String {
        let dotted = ((ask.shown.first?.text ?? "") as NSString).lastPathComponent.hasPrefix(".")
        guard let here = ask.here else { return say("This is a hidden file, or it’s in a hidden folder.", "这是隐藏文件，或在隐藏文件夹里。") }
        if here { return dotted ? say("This is a hidden file.", "这是隐藏文件。") : say("The file is in a hidden folder.", "文件在隐藏文件夹里。") }
        return dotted ? say("The file is outside this folder, and it’s hidden.", "文件不在此文件夹内，而且是隐藏文件。") : say("The file is outside this folder, in a hidden folder.", "文件不在此文件夹内，而且在隐藏文件夹里。")
    }
    /// Not known to be dangerous, only not known: orange is kept for what is.
    private var unsure: Bool { ask.care == .unknown || ask.care == .tool }
    /// The app it was asked in, by its name.
    private var there: String? { (ask.home ?? agent.flatMap(Icons.app)).map { (FileManager.default.displayName(atPath: $0.path) as NSString).deletingPathExtension } }
    private var open: String { there.map { say("Open \($0)", $0.allSatisfy(\.isASCII) ? "在 \($0) 中查看" : "在\($0)中查看") } ?? say("Open Its App", "前往原 App 查看") }
    private var count: Int { ask.what.split(separator: "\n", omittingEmptySubsequences: false).count }
    private var waiting: some View { Text(say("+\(more)", "还有 \(more) 个请求")).font(.subheadline).foregroundStyle(.secondary) }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let later {          // hanging on its own: say whose card this is, so nobody takes it for the system's
                HStack(spacing: 5) {
                    HStack(spacing: 5) { Bars().fill(Color.primary.opacity(0.65)).frame(width: 12, height: 9); Text("Crewbar").font(.subheadline.weight(.medium)) }.accessibilityElement(children: .combine)
                    Spacer(minLength: 8)
                    if more > 0 { waiting }
                    if !last, settled == nil, ask.way != .there { Button(action: go) { Image(systemName: "arrow.up.forward.app").frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).help(open).accessibilityLabel(open).solid() }          // up here it takes no room from the words
                    if settled == nil { Button(action: later) { Image(systemName: "chevron.up").font(.caption.weight(.semibold)).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.trailing, -6).help(say("Later", "稍后处理")).accessibilityLabel(say("Later", "稍后处理")).solid() }
                }
                .foregroundStyle(.secondary).frame(height: 14)
            }
            HStack(spacing: 10) {
                if let i = agent.flatMap(Icons.of) { Face(icon: i, side: named ? 24 : 30).accessibilityHidden(true) }
                else { Image(systemName: "terminal").font(.title3).foregroundStyle(.secondary).frame(width: named ? 24 : 30, height: named ? 24 : 30).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 1) { Text(wants).fontWeight(.semibold).lineLimit(3).fixedSize(horizontal: false, vertical: true); if !named { Text(part.map { say("From \($0.from)", "来自 \($0.from)") + " · " + name } ?? name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) } }.accessibilityElement(children: .combine).words("ask:who")
                Spacer(minLength: 8)
                if later == nil, more > 0 { waiting }
            }
            .contentShape(Rectangle()).onTapGesture { if !last, settled == nil, ask.way != .there { go() } }          // as with any notification: the buttons answer, the rest takes you there
            .help(last || ask.way == .there ? "" : open).accessibilityAction(named: open) { if !last, settled == nil { go() } }
            VStack(alignment: .leading, spacing: 5) {
                if ask.way == .there { Text(String(ask.what.prefix(160))).font(.system(.callout, design: .monospaced)).lineLimit(3).fixedSize(horizontal: false, vertical: true) } else { Shown(lines: ask.shown, file: ask.sort == "edit") }
                if !ask.place.isEmpty, ask.kind == .command { HStack(spacing: 4) { Image(systemName: "folder").imageScale(.small); Text(ask.place).lineLimit(1).truncationMode(.middle) }.font(.subheadline).foregroundStyle(.secondary).accessibilityElement(children: .ignore).accessibilityLabel(say("in \(ask.place)", "在 \(ask.place)")) }
                if ask.way == .there { Text(say(count > 1 ? "\(count) lines: too much to show here." : "There is too much of it to show here.", count > 1 ? "共 \(count) 行，这里放不下。" : "内容太多，这里放不下。") + (last ? say(" If you’re not sure, hold to deny it. Left to Codex, it may run right away.", "不确定就按住拒绝。交给 Codex 后，它可能直接运行。") : "")).font(.subheadline).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(10).background { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(dark ? 0.14 : 0.04)).strokeBorder(.white.opacity(dark ? 0.08 : 0.5), lineWidth: 0.5) }.accessibilityElement(children: .combine).words("ask:what").padding(.horizontal, Panel.brim - Panel.edge).padding(.top, 3)
            if let f = ask.from { Text(say("Asked by \(f)", "来自 \(f)")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).words("ask:from") }
            if let w = ask.why { Text(say("\(who) says: “\(w)”", "\(who) 的说明：“\(w)”")).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).words("ask:why") }          // its own words first: the warning is the last thing read before the buttons
            if ask.unboxed { Label { Text(say("Runs outside the sandbox.", "将在沙盒外运行。")) } icon: { Image(systemName: "lock.open.fill").foregroundStyle(.orange) }.font(.subheadline).words("ask:unboxed") }
            if let note, ask.way == .marked { Label { Text(note).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: unsure ? "questionmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(unsure ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)) }.font(.subheadline).words("ask:care") }
            if ask.spared > 0 { Text(say("Crewbar has allowed this \(ask.spared) times for you. It checks with you once a month.", "同类操作已替你允许 \(ask.spared) 次，每隔一个月跟你确认一次。")).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).words("ask:spared") }
            if ask.lasting { Label(say("Will keep running in the background", "将在后台持续运行"), systemImage: "clock.arrow.circlepath").font(.subheadline).foregroundStyle(.secondary).words("ask:lasting") }
            Group {
                if let a = settled {
                    Label(a.went == false ? say("Already handled elsewhere", "此请求已在别处处理") : a.yes ? say("Allowed", "已允许") + (a.next.map { say(". ", "，") + Habit.next($0) } ?? "") : say("Denied", "已拒绝") + (a.next.map { say(". ", "，") + Habit.next($0) } ?? ""), systemImage: a.went == false ? "clock" : a.yes ? "checkmark" : "xmark").foregroundStyle(a.yes && a.went == true ? Color.green : .primary).opacity(a.went == nil ? 0 : 1).fontWeight(.medium).frame(maxWidth: .infinity).frame(minHeight: 32)
                        .overlay(alignment: .bottom) { if let always, a.yes, a.went == true, let n = a.next, n != 1 { Button(action: always) { Text(say("Ask Every Time", "还是每次都问我")).font(.subheadline).foregroundStyle(Color(nsColor: .linkColor)).contentShape(Rectangle()) }.buttonStyle(.plain).offset(y: 20) } }
                        .padding(.bottom, always != nil && a.yes && a.went == true && a.next != nil && a.next != 1 ? 20 : 0)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.9)).animation(.smooth(duration: 0.18).delay(0.05)), removal: .opacity))
                } else {
                    HStack(spacing: 8) {
                        // a no stops the work and cannot be taken back, so a slip of the finger never gives one
                        Hold(title: say("Hold to Deny", "按住拒绝"), means: say("Deny", "拒绝"), keys: hints ? Keys.refuse : nil, mark: marks.no, awake: awake, tint: last && ask.way == .there ? .accentColor : nil, pushed: pushed == .no) { answer(false) }.modifier(Ringed(on: lit == .no)).modifier(Heard(id: .no))
                        switch ask.way {
                        case .click, .marked: Tap(title: say("Allow", "允许"), keys: hints ? Keys.allow : nil, mark: marks.yes, awake: awake, tint: ask.way == .marked ? Tap.careful : .accentColor, pushed: pushed == .yes) { answer(true) }.modifier(Ringed(on: lit == .yes)).modifier(Heard(id: .yes))
                        case .there:
                            if last { Hold(title: say("Hold to Hand Over", "按住交给 Codex 决定"), means: say("Let Codex Decide", "交给 Codex 决定"), tint: Color(white: 0.45), pushed: pushed == .yes, done: go).modifier(Ringed(on: lit == .yes)).modifier(Heard(id: .yes)) }          // letting go may be a yes, so it is held like one
                            else { Button(action: go) { Text(open).fontWeight(.medium).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 32).background(Color.accentColor, in: Capsule()).contentShape(Capsule()) }.buttonStyle(Press()).modifier(Ringed(on: lit == .yes)).modifier(Heard(id: .yes)) }
                        }
                    }.transition(.opacity.animation(.easeOut(duration: 0.1)))
                }
            }
            .padding(.horizontal, Panel.brim - Panel.edge).padding(.top, 6).solid()          // the words belong to the command, the buttons stand apart
        }
        .padding([.horizontal, .top], Panel.edge).padding(.bottom, Panel.brim).animation(.smooth(duration: 0.2), value: settled)
    }
}

/// A button's words, and the keys that do the same.
struct Keyed: View {
    let title: String, keys: [String]?                                 // as the system draws them
    var mark: String?, awake = true                                       // fainter while you type, when it would not count
    var body: some View { HStack(spacing: 6) { Text(title); if let mark, keys == nil { Text(mark).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 4).frame(minWidth: 15, minHeight: 15).overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(lineWidth: 1).opacity(0.6)).opacity(awake ? 0.7 : 0.25).animation(.easeOut(duration: 0.15), value: awake).accessibilityHidden(true) }; if let keys { HStack(spacing: 1) { ForEach(keys, id: \.self) { Image(systemName: $0) } }.font(.caption2).opacity(0.55).accessibilityHidden(true) } } }
}

/// The four bars from the menu bar.
struct Bars: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let u = r.width / 16.5
        for (i, h) in [7.0, 13, 10, 12].enumerated() { let t = r.height * h / 13; p.addRoundedRect(in: CGRect(x: r.minX + Double(i) * 4.5 * u, y: r.maxY - t, width: 3 * u, height: t), cornerSize: CGSize(width: 1.5 * u, height: 1.5 * u)) }
        return p
    }
}

/// The ring around whatever the keyboard is on.
struct Ringed: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { content.overlay { if on { Capsule().inset(by: -3).stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3) } } }
}

struct Press: ButtonStyle {                                            // answers the finger at once
    @Environment(\.accessibilityReduceMotion) private var calm
    func makeBody(configuration: Configuration) -> some View { configuration.label.brightness(configuration.isPressed ? -0.08 : 0).opacity(configuration.isPressed ? 0.8 : 1).scaleEffect(configuration.isPressed && !calm ? 0.98 : 1).animation(.spring(duration: 0.17, bounce: 0.08), value: configuration.isPressed) }
}

/// A yes: one click, orange where it takes a second look. Not in its first half second, when a finger may still be on its way to what stood here before.
struct Tap: View {
    static let careful = Color(red: 0.78, green: 0.34, blue: 0)          // white reads on it in light and dark
    let title: String, keys: [String]?; var mark: String?, awake = true; let tint: Color, pushed: Bool, done: () -> Void
    @State private var born = Date()
    @State private var ready = false                                      // a finger already on its way was meant for what stood here before
    var body: some View {
        Button { if born.timeIntervalSinceNow < -0.5 { done() } } label: { Keyed(title: title, keys: keys, mark: mark, awake: awake).fontWeight(.semibold).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 32).background(tint, in: Capsule()).contentShape(Capsule()) }
            .buttonStyle(Press()).allowsHitTesting(ready).onAppear { born = Date() }
            .task { try? await Task.sleep(nanoseconds: 500_000_000); ready = true }
            .onChange(of: pushed) { if pushed, born.timeIntervalSinceNow < -0.5 { done() } }
    }
}

/// All of what a yes would allow, line by line. More than a glance takes in scrolls in place, and says how much there is.
struct Shown: View {
    let lines: [Ask.Line]
    var file = false                                                      // the first line names the file the rest goes into
    private var text: ArraySlice<Ask.Line> { file ? lines.dropFirst() : lines[...] }
    private var marked: Bool { text.contains { $0.mark != " " } }
    private var long: Bool { text.count > 8 || text.reduce(0) { $0 + $1.text.count } > 400 }
    var body: some View {
        if file, let f = lines.first { HStack(alignment: .firstTextBaseline, spacing: 4) { Image(systemName: "doc").imageScale(.small); Text(f.text).lineLimit(2).truncationMode(.middle) }.font(.subheadline).foregroundStyle(.secondary).accessibilityElement(children: .combine) }
        if file, text.allSatisfy({ $0.text.isEmpty }) { Text(say("An empty file", "空文件")).font(.callout).foregroundStyle(.secondary) }
        else if !long, !marked { spelled(text.map(\.text).joined(separator: "\n")).font(.system(.callout, design: .monospaced)).fixedSize(horizontal: false, vertical: true) }
        else if !long { rows }
        else {
            ScrollView { rows.padding(.trailing, 8).padding(.bottom, 14) }.frame(height: 148).scrollIndicators(.visible)
                .mask { VStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16) } }          // more below, as the panel says it
            if text.count > 8 { Text(say("\(text.count) lines", "共 \(text.count) 行")).font(.caption).foregroundStyle(.secondary) }          // the fade and the scroller already say there is more
        }
    }
    /// What had to be spelled out stands out, so it is seen where it stands.
    private func spelled(_ s: String) -> Text {
        guard s.contains("\u{27E8}U+") else { return Text(kept(s)) }
        var out = Text(""), rest = Substring(s)
        while let r = rest.range(of: #"\x{27E8}U\+[0-9A-F]{4,6}\x{27E9}"#, options: .regularExpression) { out = out + Text(kept(rest[..<r.lowerBound])) + Text(rest[r]).foregroundColor(.orange).fontWeight(.semibold); rest = rest[r.upperBound...] }
        return out + Text(kept(rest))
    }
    /// A dash is no place to turn the line: "--year" and "-rf" stay in one piece, and the line turns at a space. Only how it is drawn, never what is allowed.
    private func kept<S: StringProtocol>(_ s: S) -> String { s.replacingOccurrences(of: #"-(?=\S)"#, with: "-\u{2060}", options: .regularExpression) }
    private var rows: some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, l in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if marked { Text(l.mark == "+" ? "+" : l.mark == "-" ? "\u{2212}" : " ").foregroundStyle(l.mark == "+" ? Color(nsColor: .systemGreen) : Color(nsColor: .systemRed)).fontWeight(.semibold).accessibilityLabel(l.mark == "+" ? say("added", "新增") : l.mark == "-" ? say("removed", "删除") : "") }
                    spelled(l.text.isEmpty ? " " : l.text).foregroundStyle(l.mark == "-" ? .secondary : .primary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.system(.callout, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An answer that takes a moment's pressure, so it is never a slip. Let go early and nothing has happened.
struct Hold: View {
    static let time = 0.4
    let title: String, means: String; var keys: [String]?, mark: String?, awake = true, tint: Color?; let pushed: Bool, done: () -> Void
    @State private var hint = 0                                           // counts the times it was let go too early, so only the last one clears
    @State private var early = false
    @State private var held = false
    @State private var sunk = false                                       // gives at once, as every button does, while the colour takes its time
    @State private var late: DispatchWorkItem?                            // a key held since before the card could be answered
    @State private var wait: DispatchWorkItem?
    @State private var over = false
    @State private var size = CGSize.zero
    @GestureState private var down = false
    @State private var born = Date()                                      // a finger already on its way was meant for what stood here before
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        let words = Keyed(title: early ? say("Hold Longer", "请按久一点") : title, keys: keys, mark: mark, awake: awake).fontWeight(tint == nil ? .medium : .semibold).contentTransition(.opacity).frame(maxWidth: .infinity).frame(height: 32)
        words.foregroundStyle(tint == nil ? .primary : Color.white)          // it looks like what it is, a button; held, a shade runs across it
            .background { ZStack(alignment: .leading) { if let tint { tint } else { Rectangle().fill(Wash(0.13, light: 0.07)) }; Rectangle().fill(tint == nil ? Wash(0.22, light: 0.16) : Wash(black: 0.3)).frame(width: held ? size.width : 0) } }
            .clipShape(Capsule())
            .scaleEffect(sunk && !calm ? 0.98 : 1).contentShape(Capsule())
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .gesture(DragGesture(minimumDistance: 0).updating($down) { _, d, _ in d = true }.onChanged { g in CGRect(origin: .zero, size: size).insetBy(dx: -6, dy: -6).contains(g.location) ? press() : release() }.onEnded { _ in release() })
            .onChange(of: down) { if !down { release() } }          // a drag the system takes away never ends, it only stops
            .onChange(of: pushed) { pushed ? press(byKey: true) : release() }
            .onAppear { born = Date() }.onDisappear(perform: release)
            .accessibilityElement().accessibilityLabel(means).accessibilityAddTraits(.isButton).accessibilityAction { done() }          // with VoiceOver a press is already deliberate, and it cannot be held
    }
    private func press(byKey: Bool = false) {
        guard wait == nil else { return }
        let soon = 0.5 + born.timeIntervalSinceNow
        if soon > 0 {          // a key held since before counts from here, the mouse has to press again
            if byKey, late == nil { let w = DispatchWorkItem { late = nil; press() }; late = w; DispatchQueue.main.asyncAfter(deadline: .now() + soon + 0.01, execute: w) }
            return
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(.linear(duration: Self.time)) { held = true }
        withAnimation(.spring(duration: 0.17, bounce: 0.08)) { sunk = true }
        over = false; let w = DispatchWorkItem { over = true; NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now); done() }
        wait = w; DispatchQueue.main.asyncAfter(deadline: .now() + Self.time, execute: w)
    }
    private func release() {
        late?.cancel(); late = nil
        if let w = wait, !w.isCancelled, !over { hint += 1; let n = hint; AccessibilityNotification.Announcement(say("Hold Longer", "请按久一点")).post(); withAnimation(.smooth(duration: 0.15)) { early = true }; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if n == hint { withAnimation(.smooth(duration: 0.2)) { early = false } } } }
        wait?.cancel(); wait = nil; withAnimation(.smooth(duration: 0.2)) { held = false }; withAnimation(.spring(duration: 0.17, bounce: 0.08)) { sunk = false }
    }
}

/// The card as it hangs from the menu bar.
struct Hanging: View {
    @ObservedObject var door: Door
    @ObservedObject private var keys = Keys.shared
    let ask: Ask, agent: Agent?, name: String, more: Int, later: () -> Void, go: () -> Void, resized: (CGFloat) -> Void
    var tip: CGFloat = 0.5                                                 // where the icon is above the card, from its left edge to its right
    @ObservedObject var place = Place()
    var solid: ([CGRect]) -> Void = { _ in }
    @State private var here = false
    @State private var blank = false                                      // first what it says goes, then the card itself
    @State private var faded = false
    @State private var gone = false                                       // answered: back into the icon it came from
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        AskCard(ask: ask, agent: agent, name: name, more: more, answer: { door.answer(ask, $0) }, go: go, always: { door.keep(ask) }, later: later, hints: keys.hints, marks: (keys.yes?.name, keys.no?.name), awake: keys.awake, pushed: keys.down, settled: door.settled[ask.id])
            .onChange(of: keys.down) { if keys.down == .yes, ask.way == .there, door.settled[ask.id] == nil { go() } }
            .animation(.smooth(duration: 0.15), value: keys.hints).opacity(blank ? 0 : 1)
            .frame(width: Panel.width).modifier(Glass(lifted: true))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resized($0) }
            .scaleEffect(here || calm ? 1 : 0.94, anchor: UnitPoint(x: place.home ? tip : 0.5, y: 0)).offset(y: here || calm || !place.home ? 0 : -6).animation(calm ? nil : .spring(duration: 0.24, bounce: 0.05), value: here)
            .opacity(here ? 1 : 0).animation(.easeOut(duration: 0.09), value: here)          // as the panel comes
            .scaleEffect(gone && !calm ? (place.home ? 0.06 : 0.92) : 1, anchor: place.home ? UnitPoint(x: tip, y: -0.03) : .center).opacity(faded ? 0 : 1)          // moved away from the icon, it goes where it is
            .onChange(of: door.settled[ask.id]?.went) {          // seen, then back into the icon
                guard door.settled[ask.id]?.went == true else { return }
                let stay = door.settled[ask.id]?.next == nil ? 0.6 : 3.6          // long enough to read what changes from now on
                withAnimation(.easeIn(duration: 0.26).delay(stay)) { gone = true }
                withAnimation(.easeOut(duration: 0.09).delay(stay)) { blank = true }
                withAnimation(.easeOut(duration: 0.15).delay(stay + 0.03)) { faded = true }
            }
            .padding(.top, Panel.head + Panel.gap).padding([.horizontal, .bottom], Panel.margin).frame(maxHeight: .infinity, alignment: .top)
            .onAppear { here = true }
            .onPreferenceChange(Solid.self) { solid($0) }
    }
}

/// Whether the card hangs under the icon, or where you put it.
final class Place: ObservableObject { @Published var home = true }
/// Where the buttons are, counted from the top left of the window: a pull that starts on one is the button's, anywhere else it moves the card.
struct Solid: PreferenceKey { static var defaultValue: [CGRect] = []; static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() } }
extension View { func solid() -> some View { background(GeometryReader { g in Color.clear.preference(key: Solid.self, value: [g.frame(in: .global)]) }) } }

/// A window you can take by any part that is not a button: it follows the hand, and says when it is let go. The panel and the cards are both one.
class Pulled: NSPanel {
    var solid: [CGRect] = [], card = CGRect.zero                          // the buttons and the card itself, from the top left of the window
    var pull: () -> Void = {}, drop: () -> Void = {}
    private(set) var dragging = false
    private var from: NSPoint?, start = NSPoint.zero
    override func sendEvent(_ e: NSEvent) {
        let m = e.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation          // where it was when this happened, not where it has got to since
        switch e.type {
        case .leftMouseDown:
            if dragging { dragging = false; drop() }                          // the last one was let go where nobody told us
            let p = convertPoint(fromScreen: m), at = CGPoint(x: p.x, y: frame.height - p.y)
            from = card.contains(at) && !solid.contains { $0.contains(at) } ? m : nil; start = frame.origin
            super.sendEvent(e)
        case .leftMouseDragged:
            guard let from else { super.sendEvent(e); return }
            if !dragging {
                guard hypot(m.x - from.x, m.y - from.y) >= 4 else { return }
                dragging = true          // no click any more: the card hears the button come up far away, so nothing on it counts as pressed
                if let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -9999, y: -9999), modifierFlags: [], timestamp: e.timestamp, windowNumber: windowNumber, context: nil, eventNumber: e.eventNumber, clickCount: 1, pressure: 0) { super.sendEvent(up) }
            }
            setFrameOrigin(NSPoint(x: start.x + m.x - from.x, y: start.y + m.y - from.y)); pull()
        case .leftMouseUp:
            guard from != nil else { super.sendEvent(e); return }
            from = nil; if dragging { dragging = false; drop() } else { super.sendEvent(e) }
        default: super.sendEvent(e)
        }
    }
}
/// Never takes the keyboard, so whatever is being typed goes on being typed.
final class CardWindow: Pulled {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
final class FirstClick<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

/// No cards for a while: for a meeting, a shared screen, or some peace. A mirrored display counts as one.
enum Quiet {
    static var until: Date { get { UserDefaults.standard.object(forKey: "quiet") as? Date ?? .distantPast } set { UserDefaults.standard.set(newValue, forKey: "quiet") } }
    static var on: Bool { !demo && (until > Date() || CGDisplayIsInMirrorSet(CGMainDisplayID()) != 0) }
}

/// Until when Crewbar gives the yes that one click would give. Set from the menu and nowhere else, and over by itself.
extension Pass {
    static let changed = Notification.Name("crewbar.pass")
    private static let made = Date() + 3 * 3600 - 60                     // something to look at
    static var until: Date {
        get { demo ? (CommandLine.arguments.contains("--pass") ? made : .distantPast) : UserDefaults.standard.object(forKey: "pass") as? Date ?? .distantPast }
        set { if !demo { UserDefaults.standard.set(newValue, forKey: "pass") }; NotificationCenter.default.post(name: changed, object: nil) }
    }
    static var live: Bool { on(until: until) }
}

/// Where you put the cards: at a side of the screen, or wherever you let go. Back where they came from, they come from there as before: under the icon, or at the side where the rings have slipped away.
enum Parked {
    static var berth: Berth? = demo ? (CommandLine.arguments.contains("--side") ? Berth(side: .left, x: 0, y: 0) : nil) : UserDefaults.standard.data(forKey: "card.berth").flatMap { try? JSONDecoder().decode(Berth.self, from: $0) } {
        didSet { guard !demo else { return }; if let berth, let d = try? JSONEncoder().encode(berth) { UserDefaults.standard.set(d, forKey: "card.berth") } else { UserDefaults.standard.removeObject(forKey: "card.berth") } }
    }
    static var screen = demo ? 0 : UserDefaults.standard.integer(forKey: "card.screen") { didSet { if !demo { UserDefaults.standard.set(screen, forKey: "card.screen") } } }
    /// The screen it was left on, while that one is still there.
    static var kept: NSScreen? { berth.flatMap { _ in NSScreen.screens.first { Int($0.displayID) == screen } } }
}

/// Taken by the hand: where it would stay if you let go now, the shape that says so, and remembering it.
final class Mooring {
    var hung = NSPoint.zero, high: CGFloat = 0                              // its top left corner where it belongs, and how tall it is now
    private var slot: NSPanel?, round: CGFloat = 0
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The screen the hand is on. Pushed against the very edge, the pointer is on none: then the one it is nearest to.
    static var under: NSScreen? {
        let m = NSEvent.mouseLocation
        func far(_ r: NSRect) -> CGFloat { hypot(max(r.minX - m.x, 0, m.x - r.maxX), max(r.minY - m.y, 0, m.y - r.maxY)) }
        return NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.screens.min { far($0.frame) < far($1.frame) }
    }
    /// Back where it belongs, at a side, or right here.
    private func aim(_ w: NSWindow) -> (home: Bool, berth: Berth, screen: NSScreen)? {
        guard let screen = Self.under else { return nil }
        let c = NSPoint(x: w.frame.minX + Panel.margin, y: w.frame.maxY - Panel.head - Panel.gap)
        return (abs(c.x - hung.x) < Berth.near && abs(c.y - hung.y) < Berth.near, Berth(corner: c, width: Panel.width, in: screen.visibleFrame), screen)
    }
    /// The shape of what it will be, where it will go, under the window in the hand. Going nowhere in particular: none.
    func mark(_ to: NSRect?, corner: CGFloat = Panel.corner, under w: NSWindow) {
        guard let to else { clear(); return }
        if let slot, round == corner { slot.setFrame(to, display: true); return }
        clear(); round = corner
        let s = NSPanel(contentRect: to, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        s.level = w.level; s.isOpaque = false; s.backgroundColor = .clear; s.hasShadow = false; s.isReleasedWhenClosed = false; s.ignoresMouseEvents = true; s.animationBehavior = .none; s.collectionBehavior = w.collectionBehavior; s.sharingType = w.sharingType
        s.contentView = NSHostingView(rootView: Slot(corner: corner)); s.alphaValue = 0; s.order(.below, relativeTo: w.windowNumber); slot = s
        NSAnimationContext.runAnimationGroup { $0.duration = calm ? 0 : 0.15; s.animator().alphaValue = 1 }
    }
    /// A card being pulled: near a side or its old place, the shape shows where it will go.
    func pull(_ w: NSWindow) {
        guard let a = aim(w), a.home || a.berth.side != nil else { clear(); return }
        let c = a.home ? hung : a.berth.corner(width: Panel.width, height: high, in: a.screen.visibleFrame)
        mark(NSRect(x: c.x, y: c.y - high, width: Panel.width, height: high), under: w)
    }
    /// Let go: remembered, for this and for whatever comes up next.
    func drop(_ w: NSWindow) -> (home: Bool, screen: NSScreen)? {
        clear(); guard let a = aim(w) else { return nil }
        Parked.berth = a.home ? nil : a.berth; if !a.home { Parked.screen = Int(a.screen.displayID) }
        return (a.home, a.screen)
    }
    func settle(_ w: NSWindow, at to: NSRect) {
        if calm { w.setFrame(to, display: true) } else { NSAnimationContext.runAnimationGroup { $0.duration = 0.25; $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1); w.animator().setFrame(to, display: true) } }
    }
    func clear() { slot?.close(); slot = nil }
}

/// Shows the first question nobody has put off, unless the panel is open or its own app is right there.
final class Cards {
    private let store: Store, door: Door, spot: () -> (x: CGFloat, top: CGFloat, tip: CGFloat, screen: NSScreen)?, busy: () -> Bool
    private let lives: () -> (berth: Berth, screen: NSScreen)?             // the rings have slipped away at a side: then that is where a card comes from
    private let covers: (NSRect?) -> Void                                  // where the card lies now, for the rings to make room
    private var window: CardWindow?, shown: UUID?, again: DispatchWorkItem?
    private var aside: Set<UUID> = []                                      // put off, and still waiting in the panel
    private var met: Set<UUID> = []                                        // what Codex asked before you wanted quiet: that is still yours to answer
    private var place = Place(), room = NSRect.zero, moor = Mooring()
    private var berth: Berth?, lived: (berth: Berth, screen: NSScreen)?, icon = NSPoint.zero          // where this one is, where the rings live, and the corner under the icon
    /// The card's own top left corner: it stays, and all of the card stays on the screen.
    private func corner(_ h: CGFloat) -> NSPoint { berth.map { $0.corner(width: Panel.width, height: h, in: room) } ?? icon }
    /// Where it belongs when you have not put it anywhere: with the rings at their side, otherwise under the icon.
    private func home(_ h: CGFloat) -> NSPoint { lived.map { $0.berth.corner(width: Panel.width, height: h, in: $0.screen.visibleFrame) } ?? icon }
    /// The window around a card this tall.
    private func frame(_ h: CGFloat) -> NSRect {
        let c = corner(h)
        return NSRect(x: c.x - Panel.margin, y: c.y - h - Panel.margin, width: Panel.width + Panel.margin * 2, height: h + Panel.head + Panel.gap + Panel.margin)
    }
    private func tell() { covers(window.map { _ in let c = corner(moor.high); return NSRect(x: c.x, y: c.y - moor.high, width: Panel.width, height: moor.high) }) }
    /// Let go: it stays there, and the next one comes up there too.
    private func drop(_ w: CardWindow) {
        guard let a = moor.drop(w) else { return }
        let back = a.home ? lived : nil
        berth = Parked.berth ?? back?.berth; place.home = berth == nil; room = (back?.screen ?? a.screen).visibleFrame
        moor.settle(w, at: frame(moor.high)); tell()
    }
    init(store: Store, door: Door, spot: @escaping () -> (x: CGFloat, top: CGFloat, tip: CGFloat, screen: NSScreen)?, busy: @escaping () -> Bool, lives: @escaping () -> (berth: Berth, screen: NSScreen)?, covers: @escaping (NSRect?) -> Void) { (self.store, self.door, self.spot, self.busy, self.lives, self.covers) = (store, door, spot, busy, lives, covers) }

    func look() {
        aside.formIntersection(door.asks.map(\.id)); met.formIntersection(door.asks.map(\.id))
        if !Quiet.on { met.formUnion(door.asks.filter { $0.agent == "codex" }.map(\.id)) }
        if Quiet.on { door.asks.filter { !met.contains($0.id) }.forEach(door.release); hide(); return }          // the usual prompts and notifications take over, and those mind Focus
        let open = door.asks.filter { a in !aside.contains(a.id) && !(a.id != shown && watching(a)) }
        // Its app may stop being in front, you may walk away from it, or the icon may not be up yet: look again while something waits.
        again?.cancel(); again = nil
        if window == nil || open.isEmpty, !door.asks.isEmpty { let w = DispatchWorkItem { [weak self] in self?.look() }; again = w; DispatchQueue.main.asyncAfter(deadline: .now() + (open.isEmpty ? 15 : 1), execute: w) }
        guard !busy(), let ask = open.first(where: { $0.id == shown }) ?? open.first, let at = spot() else { hide(); return }
        if ask.id == shown { return }
        hide()
        let agent = store.who(ask), job = agent?.jobs.first { $0.id == ask.session }
        lived = lives(); berth = Parked.berth ?? lived?.berth; icon = NSPoint(x: at.x + Panel.margin, y: at.top - Panel.gap)
        place = Place(); place.home = berth == nil; room = (Parked.berth == nil ? lived?.screen : Parked.kept)?.visibleFrame ?? at.screen.visibleFrame; moor.high = 420; moor.hung = home(420)
        let w = CardWindow(contentRect: frame(moor.high), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.pull = { [weak self, weak w] in if let self, let w { moor.pull(w) } }; w.drop = { [weak self, weak w] in if let self, let w { drop(w) } }
        w.level = .statusBar; w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.isReleasedWhenClosed = false; w.animationBehavior = .none
        w.sharingType = demo ? .readOnly : .none                                         // left out of screenshots and most recordings
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        w.contentView = FirstClick(rootView: Hanging(door: door, ask: ask, agent: agent, name: job?.project ?? ask.name ?? ask.folder, more: open.count - 1,
            later: { [weak self] in self?.leave(ask) },
            go: { [weak self] in self?.leave(ask); Icons.show(ask, agent, job) },
            resized: { [weak self, weak w] h in guard let self, let w else { return }; moor.high = h; moor.hung = home(h); w.card = CGRect(x: Panel.margin, y: Panel.head + Panel.gap, width: Panel.width, height: h); if !w.dragging { w.setFrame(frame(h), display: true); tell() } },
            tip: (at.tip - at.x - Panel.margin) / Panel.width, place: place, solid: { [weak w] in w?.solid = $0 }))
        window = w; shown = ask.id; tell()
        Keys.shared.take(yes: ask.way != .there)
        w.orderFrontRegardless()
        NSAccessibility.post(element: w, notification: .announcementRequested, userInfo: [.announcement: say("\(agent?.name ?? ask.name ?? ask.agent) needs your OK: \(ask.what)", "\(agent?.name ?? ask.name ?? ask.agent) 请求批准：\(ask.what)") + (ask.unboxed ? say(", outside the sandbox", "，将在沙盒外运行") : ""), .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    /// Codex may run what nobody answered, so its question stays open until you say, or until Codex gives up waiting. Everyone else asks again by themselves.
    private func leave(_ a: Ask) { if a.agent == "codex" { aside.insert(a.id); look() } else { door.release(a) } }
    /// Its own app is in front and asks there already. Codex is not asking: it waits for us, and would go ahead if we let go.
    private func watching(_ a: Ask) -> Bool {
        guard !demo, a.agent != "codex", let agent = store.agents.first(where: { $0.id == a.agent }), let app = Icons.app(of: agent) else { return false }
        return NSWorkspace.shared.frontmostApplication?.bundleURL == app && !Icons.elsewhere(a, agent, agent.jobs.first { $0.id == a.session }) && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 60
    }
    private func hide() {
        guard let w = window else { return }
        window = nil; shown = nil; w.ignoresMouseEvents = true; Keys.shared.drop(); moor.clear(); tell()
        NSAnimationContext.runAnimationGroup({ $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : Shell.fade; $0.timingFunction = CAMediaTimingFunction(name: .easeOut); w.animator().alphaValue = 0 }, completionHandler: { w.contentView = nil; w.close() })
    }
}
