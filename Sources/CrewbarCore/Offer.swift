import Foundation

/// Places that give tokens away on their own official pages. Looked up by hand and shipped with the app. A newer list is fetched only when somebody clicks for it.
public struct Offer: Equatable {
    public let name, gives: String
    public let page: URL
    public let ends: Date?                                                 // the last moment it can be claimed, when the page names one
    /// The day the official pages were last read.
    public static let checked = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 12, day: 28).date!
    init(_ name: String, _ gives: String, _ page: String, ends: Date? = nil) { self.name = name; self.gives = gives; self.page = URL(string: page)!; self.ends = ends }

    /// Where the newer list is, next to the code. Nothing but this file is asked for, and only when somebody clicks.
    public static let source: URL? = URL(string: "https://raw.githubusercontent.com/yan-debuger/crewbar/main/token-hunter.json")

    /// Those that fill up again, and those given once.
    public static func all(now: Date = Date()) -> (again: [Offer], once: [Offer]) {
        List(checked: checked, again: again, once: once).open(now: now)
    }
    /// The list this copy came with.
    public static var shipped: List { List(checked: checked, again: again, once: once) }

    /// A list and the day its pages were read.
    public struct List: Equatable {
        public let checked: Date
        let again, once: [Offer]
        public func open(now: Date = Date()) -> (again: [Offer], once: [Offer]) { (Offer.open(again, now: now), Offer.open(once, now: now)) }
        var all: [Offer] { again + once }

        private struct File: Decodable {
            struct Words: Decodable { let name, gives, page: String? }
            struct Row: Decodable { let kind, name, gives, page: String; let ends: String?; let zh: Words? }
            struct Maybe: Decodable { let row: Row?; init(from d: Decoder) throws { row = try? Row(from: d) } }          // one row that makes no sense does not take the others with it
            let version: Int, checked: String, offers: [Maybe]
        }
        /// What came from the net, taken only as far as it is what it should be: short plain words and the address of an https page. Nil when it is no list at all.
        public static func read(_ data: Data, now: Date = Date()) -> List? {
            guard data.count <= 262_144, let f = try? JSONDecoder().decode(File.self, from: data), f.version == 1, let day = day(f.checked, "UTC"), day < now + 2 * 86400 else { return nil }
            var again: [Offer] = [], once: [Offer] = [], seen = Set<String>()
            for r in f.offers.prefix(200).compactMap(\.row) {
                let name = say(r.name, r.zh?.name ?? r.name), gives = say(r.gives, r.zh?.gives ?? r.gives), page = say(r.page, r.zh?.page ?? r.page), ends = r.ends ?? ""
                guard plain(name, 40), plain(gives, 90), safe(page), ends.isEmpty || Self.day(ends, "Asia/Shanghai") != nil, seen.insert(name).inserted else { continue }
                let o = Offer(name, gives, page, ends: Self.day(ends, "Asia/Shanghai").map { $0 + 86400 })          // the day it names counts in full
                if r.kind == "again" { again.append(o) } else if r.kind == "once" { once.append(o) }
            }
            return again.isEmpty && once.isEmpty ? nil : List(checked: day, again: again, once: once)
        }
        private static func plain(_ s: String, _ most: Int) -> Bool { !s.trimmingCharacters(in: .whitespaces).isEmpty && s.count <= most && !s.unicodeScalars.contains { [.control, .format, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) } }
        private static func safe(_ s: String) -> Bool {
            guard s.count <= 300, s.allSatisfy(\.isASCII), let u = URLComponents(string: s), u.url != nil else { return false }
            return u.scheme == "https" && u.user == nil && u.password == nil && u.port == nil && u.host.map { $0.contains(".") && !$0.hasPrefix(".") && $0.contains(where: \.isLetter) } == true
        }
        private static func day(_ s: String, _ zone: String) -> Date? {
            guard s.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil else { return nil }
            let n = s.split(separator: "-").compactMap { Int($0) }; var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!
            guard let d = c.date(from: DateComponents(year: n[0], month: n[1], day: n[2])), c.component(.day, from: d) == n[2], c.component(.month, from: d) == n[1] else { return nil }
            return d
        }
        /// What this one says that the other did not, by name.
        public func news(since old: List, now: Date = Date()) -> (added: Set<String>, changed: Set<String>) {
            let was = Dictionary(old.all.map { ($0.name, $0) }) { a, _ in a }, mine = open(now: now), now = mine.again + mine.once
            return (Set(now.filter { was[$0.name] == nil }.map(\.name)), Set(now.filter { o in was[o.name].map { $0 != o } ?? false }.map(\.name)))
        }
    }
    static func open(_ all: [Offer], now: Date) -> [Offer] { all.filter { ($0.ends ?? .distantFuture) > now } }
    /// The first moment of a day in Beijing.
    static func beijing(_ y: Int, _ m: Int, _ d: Int) -> Date { DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "Asia/Shanghai"), year: y, month: m, day: d).date! }
    private static var again: [Offer] { [
        Offer("OpenRouter", say("50 requests a day on free models", "免费模型每天 50 次"), "https://openrouter.ai/settings/keys"),
        Offer("Groq", say("100 requests a day per model", "每个模型每天 100 次"), "https://console.groq.com/keys"),
        Offer("Cloudflare Workers AI", say("10,000 Neurons a day", "每天 1 万 Neurons"), "https://developers.cloudflare.com/workers-ai/platform/pricing/"),
        Offer("Gemini API", say("Free tier, may be used for training", "有免费档，内容可能用于改进产品"), "https://aistudio.google.com/api-keys"),
        Offer("Z.ai", say("GLM-4.7-Flash is free", "GLM-4.7-Flash 免费"), "https://z.ai/manage-apikey/apikey-list"),
        Offer("Kilo", say("Free models, no sign-up needed", "有免费模型，不用注册"), "https://kilo.ai/docs/gateway/models-and-providers"),
    ] }
    private static var once: [Offer] { [
        Offer(say("Alibaba Cloud Model Studio", "阿里云百炼"), say("About 1M per model. Cap it, or it bills", "每个模型约 100 万，先开“用完即停”，否则会扣费"), say("https://www.alibabacloud.com/help/en/model-studio/new-free-quota", "https://help.aliyun.com/zh/model-studio/new-free-quota")),
        Offer(say("Volcano Ark", "火山方舟"), say("A free allowance for each model", "每个模型各送一份额度"), "https://www.volcengine.com/docs/82379/1399514"),
        Offer(say("Tencent TokenHub", "腾讯云 TokenHub"), say("1M tokens per model, to Dec 31 in Beijing", "每个语言模型 100 万，北京时间 12 月 31 日截止"), "https://cloud.tencent.com/document/product/1823/130053", ends: beijing(2027, 1, 1)),
    ] }
}
