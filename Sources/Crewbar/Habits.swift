import AppKit
import CrewbarCore
import SwiftUI

/// The habits and the record, as the windows see them. The keeping is HabitBook's.
final class Habits: ObservableObject {
    static let shared = Habits()
    static var on: Bool { get { UserDefaults.standard.object(forKey: "habits") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "habits") } }
    typealias Entry = HabitBook.Entry
    private let book: HabitBook

    private init() {
        if demo {          // something to look at
            let p = "~/Projects/Tide Tables", now = Date()
            var test = Habit(); test.yes = 7; test.passed = 12; test.asked = now - 86400 * 3
            var push = Habit(); push.yes = 6; push.passed = 3; push.out = true
            let made: [(Date, String, String, String, HabitBook.By, String, String)] = [
                (now - 1500, p, "edit", p + "/Sources/Tide.swift", .yes, say("change “Tide.swift”", "修改“Tide.swift”"), "claude"), (now - 3300, p, "", "rm -rf build", .no, say("permanently delete “build”", "永久删除“build”"), "codex"),
                (now - 5400, p, "npm test", "npm test", CommandLine.arguments.contains("--pass") ? .timed : .habit, say("run the tests", "运行测试"), "claude"), (now - 86400 - 3000, "~/Projects/Field Notes", "edit", "~/Projects/Field Notes/notes/week-52.md", .habit, say("change “week-52.md”", "修改“week-52.md”"), "codex"),
                (now - 86400 - 9000, p, "git push", "git push -u origin tides", .yes, say("push code", "推送代码"), "claude"), (now - 86400 * 3, p, "git add, git commit", "git add Sources/Tide.swift && git commit -m 'Fix the neap tide'", .habit, say("commit changes", "提交改动"), "claude")]
            let entries = made.enumerated().map { Entry(id: $0, at: $1.0, place: $1.1, sort: $1.2, what: $1.3, by: $1.4, gist: $1.5, agent: $1.6) }
            book = HabitBook(folder: nil, habits: [p + "\nnpm test": test, p + "\ngit push": push], entries: entries)
        } else { book = HabitBook(folder: NSHomeDirectory() + "/Library/Application Support/Crewbar") }
        book.changed = { [weak self] in DispatchQueue.main.async { self?.objectWillChange.send() } }
    }
    /// Nil when this one goes through unasked. Switched off, nothing is counted, and only what you allow for a while goes through.
    func meets(_ ask: Ask) -> Int? { book.meets(ask, habits: Self.on, pass: Pass.until) }
    func answered(_ ask: Ask, _ yes: Bool) -> Int? { Self.on ? book.answered(ask, yes) : nil }
    func told(_ ask: Ask, _ yes: Bool) { book.told(ask, yes) }
    func forget(_ key: String) { book.forget(key) }
    var kept: [(key: String, habit: Habit)] { book.kept }
    var entries: [Entry] { book.entries }
}

/// Every answer, yours and the ones given for you, in plain words: for whoever never typed a command, and easy to search.
struct RecordView: View {
    @ObservedObject var habits = Habits.shared
    enum Kind: String, CaseIterable { case all, yes, no, unasked }
    @State var kind = Kind.all
    @State private var find = ""
    @State private var project = ""                                       // empty: all of them
    private static let zone = Locale(identifier: say("en_US", "zh_CN"))
    private static let day: DateFormatter = { let f = DateFormatter(); f.locale = zone; f.dateStyle = .full; f.timeStyle = .none; f.doesRelativeDateFormatting = true; return f }()
    private static let time: DateFormatter = { let f = DateFormatter(); f.locale = zone; f.dateStyle = .none; f.timeStyle = .short; return f }()

    private func name(_ k: Kind) -> String { switch k { case .all: say("All", "全部"); case .yes: say("Allowed", "你允许的"); case .no: say("Denied", "你拒绝的"); case .unasked: say("Automatic", "自动允许的") } }
    private func fits(_ e: Habits.Entry, _ k: Kind) -> Bool { k == .all || k == .yes && e.by == .yes || k == .no && e.by == .no || k == .unasked && e.unasked }
    private func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private func title(_ e: Habits.Entry) -> String { capital(e.gist.isEmpty ? Habit.name(e.sort) : e.gist) }          // lines from before only know their kind
    private func under(_ e: Habits.Entry) -> String {
        let who = Switch(rawValue: e.agent)?.name ?? (e.agent == "script" ? say("A script", "脚本") : e.agent)
        let how = switch e.by { case .yes: say("You allowed it", "你允许了"); case .no: say("You denied it", "你拒绝了"); case .habit: say("Allowed for you", "已替你允许"); case .timed: say("Allowed for you during Allow Automatically", "自动允许期间放行") }
        return [how, who, e.project].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private func how(_ h: Habit) -> String {
        (h.every == 0 ? say("No longer asked", "不再询问") : h.every == 2 ? say("Asked every other time", "每两次询问一次") : say("Asked every fourth time", "每四次询问一次"))
            + (h.passed > 0 ? say(". Allowed for you \(h.passed) times", "，已替你允许 \(h.passed) 次") : "")
    }
    private func mark(_ e: Habits.Entry) -> some View {
        Image(systemName: e.by == .no ? "xmark.circle.fill" : e.by == .yes ? "checkmark.circle.fill" : "bolt.circle.fill").foregroundStyle(e.by == .no ? Color.red : e.by == .yes ? .green : .blue).imageScale(.large).accessibilityHidden(true)          // the line below says it in words
    }
    var body: some View {
        let all = habits.entries, kept = habits.kept, live = Set(kept.map(\.key))
        let near = all.filter { e in (project.isEmpty || e.project == project) && (find.isEmpty || [e.what, e.project, title(e)].contains { $0.localizedCaseInsensitiveContains(find) }) }
        let shown = near.filter { fits($0, kind) }
        let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.at) }.sorted { $0.key > $1.key }
        let top = !kept.isEmpty && find.isEmpty && project.isEmpty && (kind == .all || kind == .unasked)          // the list of what is asked less, with the button that ends it
        let latest = Set(Dictionary(shown.filter(\.unasked).map { ($0.key, $0.id) }, uniquingKeysWith: { a, _ in a }).values)          // without that list the button stands once for each, at its newest line
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(say("Activity", "活动记录")).font(.system(size: 24, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField(say("Search", "搜索"), text: $find).textFieldStyle(.plain).font(.system(size: 13))
                    if !find.isEmpty { Button { find = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel(say("Clear", "清除")) }
                }
                .padding(.horizontal, 11).frame(width: 190, height: 30).background(Capsule().fill(Wash(0.09, light: 0.055)))
            }
            .padding(.top, Kit.top - 6).padding(.bottom, 14)
            HStack(spacing: 8) {
                Choice(all: Kind.allCases, name: name, at: $kind)
                Spacer(minLength: 0)
                Menu {
                    Button(say("All Projects", "所有项目")) { project = "" }; Divider()
                    ForEach(Array(Set(all.map(\.project))).filter { !$0.isEmpty }.sorted(), id: \.self) { p in Button(p) { project = p } }
                } label: { Text(project.isEmpty ? say("All Projects", "所有项目") : project) }.menuStyle(.button).buttonStyle(Pill()).fixedSize()
            }
            .padding(.bottom, 12)
            Line()
            if all.isEmpty && kept.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.shield").font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
                    Text(say("Nothing here yet", "还没有记录")).font(.headline)
                    Text(say("What you allow and deny is listed here, and so is every time Crewbar says yes for you.", "你允许和拒绝的，还有 Crewbar 替你允许的，每一次都会列在这里。"))
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 340)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding(24)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        if top {
                            Block(title: say("Asked Less Often", "已经少问的操作")) {
                                ForEach(kept, id: \.key) { k in
                                    let parts = k.key.components(separatedBy: "\n"), n = Habit.name(parts.last ?? ""), where_ = (parts[0] as NSString).lastPathComponent
                                    Row(say(capital(n) + " in " + where_, "在 " + where_ + " 里" + n), how(k.habit)) { Button(say("Ask Every Time", "还是每次都问我")) { habits.forget(k.key) }.buttonStyle(Pill()) }
                                }
                            }
                        }
                        if shown.isEmpty, !top { Text(say("Nothing matches.", "没有符合的记录。")).foregroundStyle(.secondary) }
                        ForEach(days, id: \.key) { day, list in
                            VStack(alignment: .leading, spacing: 0) {
                                Heading(Self.day.string(from: day)).padding(.bottom, 6)
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(list) { e in
                                        if e.id != list.first?.id { Line(inset: 30) }
                                        HStack(alignment: .top, spacing: 12) {
                                            mark(e).font(.system(size: 16)).frame(width: 18)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(title(e)).font(.system(size: 14))
                                                Text(under(e)).font(.system(size: 12)).foregroundStyle(.secondary)
                                                Text(e.what).font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.tail).textSelection(.enabled).help(e.what)
                                            }
                                            Spacer(minLength: 12)
                                            if !top, live.contains(e.key), latest.contains(e.id) { Button(say("Ask Every Time", "还是每次都问我")) { habits.forget(e.key) }.buttonStyle(Pill()) }
                                            Text(Self.time.string(from: e.at)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).padding(.top, 1)
                                        }
                                        .padding(.vertical, 10)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Kit.edge).padding(.vertical, 20)
                }
                .padding(.horizontal, -Kit.edge)
            }
        }
        .padding(.horizontal, Kit.edge)
    }
}
