import AppKit
import CrewbarCore
import SwiftUI
import WidgetKit

struct Moment: TimelineEntry { let date: Date; let crew: [Snapshot.One]; var ran = true }

struct Source: TimelineProvider {
    /// The real home folder: inside the sandbox the usual one points into the widget's own container.
    static let folder = Snapshot.folder(home: URL(fileURLWithPath: getpwuid(getuid()).flatMap { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()))
    static func crew(at now: Date) -> [Snapshot.One] { Snapshot.read(folder)?.crew(at: now) ?? [] }
    /// For the widget gallery, before the app has ever run.
    static var sample: [Snapshot.One] {
        let now = Date()
        return [Snapshot.One(id: "claude", name: "Claude Code", left: 0.72, read: now, jobs: [.init(project: "Tide Tables", step: say("Waiting for you", "等待回复"), state: .asking, since: now - 140), .init(project: "Paper Garden", step: say("Thinking", "正在思考"), since: now - 750)]),
                Snapshot.One(id: "codex", name: "Codex", left: 0.41, read: now)]
    }
    func placeholder(in _: Context) -> Moment { Moment(date: Date(), crew: Self.sample) }
    func getSnapshot(in c: Context, completion: @escaping (Moment) -> Void) {
        let crew = Self.crew(at: Date()); completion(Moment(date: Date(), crew: crew.isEmpty && c.isPreview ? Self.sample : crew))
    }
    /// The app wakes the widget when something changes; the quarter hour is for when the app is not there.
    func getTimeline(in _: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let now = Date(), crew = Self.crew(at: now)
        let ran = Snapshot.read(Self.folder) != nil
        let turns = crew.compactMap(\.resets).filter { $0 > now && $0 < now + 900 }.sorted().map { $0 + 1 }          // an allowance that starts over makes its number old
        completion(Timeline(entries: ([now] + turns).map { Moment(date: $0, crew: crew, ran: ran) }, policy: .after(now + 900)))
    }
}

struct Front: View {
    let moment: Moment
    @Environment(\.widgetFamily) private var family
    var body: some View { Face(moment: moment, family: family).widgetURL(moment.crew.pressing.map(\.link) ?? URL(string: "crewbar://agent")) }
}

extension [Snapshot.One] {
    /// Whoever holds the job that matters most.
    var pressing: Snapshot.One? { [Job.State.asking, .failed, .working].lazy.compactMap { s in first { $0.jobs.first?.state == s } }.first }
    /// The four worth a glance: who needs you, who is busy, then whoever still has a number to show.
    func four(at now: Date) -> [Snapshot.One] {
        func rank(_ a: Snapshot.One) -> Int { switch a.mood { case .asking: 0; case .failed: 1; case .working: 2; case nil: a.left != nil && !a.isStale(at: now) ? 3 : 4 } }
        return Array((0...4).flatMap { r in filter { rank($0) == r } }.prefix(4))
    }
}

/// For a glance, the way the Mac shows its batteries: a ring each, a sign on whoever needs you. The words are in the panel, one click away.
struct Face: View {
    let moment: Moment, family: WidgetFamily
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.accessibilityDifferentiateWithoutColor) private var plain
    private var ring: CGFloat { family == .systemSmall ? 58 : 64 }

    var body: some View {
        let crew = moment.crew.four(at: moment.date)
        if crew.isEmpty { Text(moment.ran ? say("Start a Claude Code session and it shows up here.", "在 Claude Code 中开始会话后，会显示在此处。") : say("Open Crewbar once to fill this in.", "打开 Crewbar 以显示内容。")).font(.subheadline).foregroundStyle(.secondary) }
        else if family == .systemSmall {
            Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow { spot(crew, 0); spot(crew, 1) }
                GridRow { spot(crew, 2); spot(crew, 3) }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(spacing: 8) { spot(crew, i); Text(i < crew.count ? number(crew[i]) : " ").font(.title3).monospacedDigit().lineLimit(1).accessibilityHidden(true) }.frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func number(_ a: Snapshot.One) -> String { a.left == nil || a.isStale(at: moment.date) ? "–" : a.level(at: moment.date) }

    /// An empty place keeps its ring, so three look as settled as four.
    @ViewBuilder private func spot(_ crew: [Snapshot.One], _ i: Int) -> some View {
        if i < crew.count {
            Link(destination: crew[i].link) {
                Ring(one: crew[i], size: ring, now: moment.date, hole: Hole(side: crew[i].mood == .asking || crew[i].mood == .failed ? hole : 0, at: spot))
                    .overlay { sign(crew[i]).position(x: spot.x, y: spot.y) }
                    .accessibilityElement(children: .ignore).accessibilityLabel(crew[i].spoken(at: moment.date, glance: true))
            }
        } else { Circle().stroke(.primary.opacity(0.08), lineWidth: ring / 11).padding(ring / 22).frame(width: ring, height: ring).accessibilityHidden(true) }
    }

    /// Where the panel has its dot: on the ring itself, half past one.
    private var spot: CGPoint { let r = (ring - ring / 11) / 2 * CGFloat(0.5).squareRoot(); return CGPoint(x: ring / 2 + r, y: ring / 2 - r) }
    private var signed: Bool { plain || mode != .fullColor }
    private var hole: CGFloat { signed ? 21 : 15 }

    /// A dot, as in the panel. A sign where colour is not enough, or where the system tints everything alike.
    @ViewBuilder private func badge(_ name: String, _ tint: Color) -> some View {
        if !signed { Circle().fill(tint).frame(width: 11, height: 11) }
        else if mode == .fullColor { Image(systemName: name).symbolRenderingMode(.palette).foregroundStyle(.white, tint).font(.system(size: 16)) }
        else { Image(systemName: name).font(.system(size: 16)).widgetAccentable() }
    }

    @ViewBuilder private func sign(_ a: Snapshot.One) -> some View {
        switch a.mood {
        case .asking: badge("questionmark.circle.fill", .orange)
        case .failed: badge("exclamationmark.triangle.fill", .red)
        case .working, nil: EmptyView()
        }
    }
}

extension Snapshot.One { var link: URL { URL(string: "crewbar://agent")!.appendingPathComponent(id) } }

struct Icon: View {
    let one: Snapshot.One, size: CGFloat
    /// Keeps its own colours when the system tints the widget, or every icon would be the same square.
    @ViewBuilder private func picture(_ i: Image) -> some View { if #available(macOS 15, *) { i.widgetAccentedRenderingMode(.fullColor) } else { i } }
    var body: some View {
        if let i = NSImage(contentsOf: Source.folder.appendingPathComponent("\(one.id).png")) { picture(Image(nsImage: i).resizable().interpolation(.high)).frame(width: size, height: size) }
        else { Text(one.name.prefix(1)).font(.system(size: size * 0.7, weight: .semibold)).frame(width: size, height: size) }
    }
}

/// Everything but a round hole, where a sign goes.
struct Hole: Shape {
    let side: CGFloat, at: CGPoint
    func path(in r: CGRect) -> Path { var p = Path(r.insetBy(dx: -8, dy: -8)); p.addEllipse(in: CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side)); return p }
}

/// What is left, around the icon. An empty ring means there is no number to trust.
struct Ring: View {
    let one: Snapshot.One, size: CGFloat, now: Date, hole: Hole          // in the ring only, the icon stays whole
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let left = one.isStale(at: now) ? nil : one.left
        ZStack {
            ZStack {
                Circle().stroke(.primary.opacity(scheme == .dark ? 0.19 : 0.12), lineWidth: size / 11)
                if let left {
                    Circle().trim(from: 0, to: left).stroke(Glance.low(left) ? AnyShapeStyle(.red) : AnyShapeStyle(.primary.opacity(0.85)), style: StrokeStyle(lineWidth: size / 11, lineCap: .round)).rotationEffect(.degrees(-90)).widgetAccentable()
                }
            }
            .padding(size / 22).frame(width: size, height: size).mask { hole.fill(style: FillStyle(eoFill: true)) }
            Icon(one: one, size: size * 0.54)
        }
        .frame(width: size, height: size)
    }
}

@main struct CrewbarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "crew", provider: Source()) { Front(moment: $0).containerBackground(.fill.tertiary, for: .widget) }
            .configurationDisplayName(say("Crew", "AI 团队")).description(say("What is left for each agent, and who is waiting for you.", "查看各 AI 的剩余额度和待处理的请求。"))
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
