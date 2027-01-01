import SwiftUI
import CrewbarCore

/// The list, and the one look for a newer one that somebody clicked for. It never looks by itself.
final class Hunter: ObservableObject {
    enum State: Equatable { case idle, asking, same, new(Int, Int), failed }
    static let shared = Hunter()
    @Published private(set) var list = Offer.shipped
    @Published private(set) var state = State.idle
    @Published private(set) var added: Set<String> = []
    @Published private(set) var changed: Set<String> = []
    private let line = Purse.line()
    private static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Crewbar/offers.json")
    /// In a demo the address can be given, so that it can be tried against this Mac.
    static let source: URL? = demo ? CommandLine.arguments.firstIndex(of: "--offers-from").flatMap { CommandLine.arguments.count > $0 + 1 ? URL(string: CommandLine.arguments[$0 + 1]) : nil } : Offer.source

    init() { if !demo, let d = try? Data(contentsOf: Self.file), let l = Offer.List.read(d), l.checked > list.checked { list = l } }          // after an update the one that came with the app may be newer
    func look() {
        guard let u = Self.source, state != .asking else { return }
        state = .asking
        line.dataTask(with: URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)) { [weak self] data, reply, _ in
            guard let self else { return }
            guard (reply as? HTTPURLResponse)?.statusCode == 200, let data, let l = Offer.List.read(data) else { return state = .failed }
            guard l.checked > list.checked else { return state = .same }
            (added, changed) = l.news(since: list); list = l; state = .new(added.count, changed.count)
            if !demo { try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true); try? data.write(to: Self.file, options: .atomic) }
        }.resume()
    }
}

/// Where tokens are given away. A window of its own, from the menu and from the usage page.
/// Every button goes to the official page in the browser, and signing up is left to whoever wants it.
struct OffersView: View {
    @ObservedObject private var hunter = Hunter.shared
    var body: some View {
        let lists = hunter.list.open()
        VStack(alignment: .leading, spacing: 26) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Token Hunter").font(.system(size: 24, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(told ?? say("Free tokens, straight from who gives them. Checked \(Self.day(hunter.list.checked)).", "官方在送的免费额度，\(Self.day(hunter.list.checked))核对过。"))
                        .font(.system(size: 13)).foregroundStyle(hunter.state == .failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if Hunter.source != nil {
                    Button { hunter.look() } label: { if hunter.state == .asking { ProgressView().controlSize(.mini).frame(width: 52) } else { Text(say("Check for Updates", "检查更新")) } }
                        .buttonStyle(Pill()).disabled(hunter.state == .asking).accessibilityLabel(say("Check for Updates", "检查更新")).padding(.top, 3)
                }
            }
            group(say("Fills Up Again", "用完还会再有"), lists.again)
            group(say("Given Once", "只送一次"), lists.once)
            Foot(say("You sign up on each company’s own page. What they give may change any day, so go by what it says there.", "在各家自己的网页上注册和领取。送多少随时会变，以它们的页面为准。"))
        }
        .padding(.horizontal, Kit.edge).padding(.top, Kit.top).padding(.bottom, 28).frame(maxWidth: .infinity, alignment: .topLeading).fixedSize(horizontal: false, vertical: true)
    }
    private var told: String? {
        switch hunter.state {
        case .idle, .asking: nil
        case .same: say("This is the latest list.", "已经是最新的了。")
        case .failed: say("Couldn’t get the list. Try again later.", "没拿到新名单，过会儿再试。")
        case .new(0, 0): say("Checked again, nothing new.", "重新核对过，没有变化。")
        case .new(let a, let c): say([a > 0 ? "\(a) new" : "", c > 0 ? "\(c) changed" : ""].filter { !$0.isEmpty }.joined(separator: ", ") + ".", [a > 0 ? "新增 \(a) 家" : "", c > 0 ? "\(c) 家有变化" : ""].filter { !$0.isEmpty }.joined(separator: "，") + "。")
        }
    }
    @ViewBuilder private func group(_ title: String, _ list: [Offer]) -> some View {
        if !list.isEmpty {
            Block(title: title) {
                ForEach(list, id: \.name) { o in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {          // what there is to have comes first, who gives it second
                            HStack(spacing: 6) { Text(o.gives).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true); if hunter.added.contains(o.name) { tag(say("New", "新")) } else if hunter.changed.contains(o.name) { tag(say("Changed", "有变化")) } }
                            Text(o.name).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Button(say("Get", "领取")) { if o.page.scheme == "https" { NSWorkspace.shared.open(o.page) } }.buttonStyle(Pill()).help(o.page.host ?? "").accessibilityLabel(say("Get from \(o.name)", "去 \(o.name) 领取"))
                    }
                    .padding(.vertical, 9).modifier(Ruled()).accessibilityElement(children: .combine)
                }
            }
        }
    }
    private func tag(_ t: String) -> some View { Text(t).font(.system(size: 10, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Color.accentColor)) }
    private static func day(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: say("en_US", "zh_CN")); f.timeZone = TimeZone(identifier: "UTC"); f.setLocalizedDateFormatFromTemplate("yMMMd"); return f.string(from: d) }
}

/// A window of our own. Crewbar has no menu bar, so nothing else would answer ⌘W, or copy and paste. It also comes to the desktop you are on, where it was asked for.
final class Plain: NSWindow {
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else { return super.performKeyEquivalent(with: e) }
        switch e.charactersIgnoringModifiers {
        case "w": performClose(nil); return true
        case "c": if NSApp.sendAction(#selector(NSText.copy), to: nil, from: self) { return true }
        case "v": if NSApp.sendAction(#selector(NSText.paste), to: nil, from: self) { return true }
        case "x": if NSApp.sendAction(#selector(NSText.cut), to: nil, from: self) { return true }
        case "a": if NSApp.sendAction(#selector(NSText.selectAll), to: nil, from: self) { return true }
        default: break
        }
        return super.performKeyEquivalent(with: e)
    }
}
