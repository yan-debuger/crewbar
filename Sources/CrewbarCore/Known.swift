import Foundation

/// AI apps that can be told by their bundle id. Whichever of these is on the Mac shows up without a feed.
public enum Known {
    public static let apps: [(id: String, bundle: String)] = [
        ("codex", "com.openai.codex"), ("cursor", "com.todesktop.230313mzl4w4u92"), ("antigravity", "com.google.antigravity"), ("gemini", "com.google.GeminiMacOS"),
        ("doubao", "com.work.pc.doubao"), ("doubao-chat", "com.bot.pc.doubao"), ("qwen", "cn.qwenwork.desktop.mac"), ("workbuddy", "com.workbuddy.workbuddy-ai"),
        ("trae", "com.trae.app"), ("kiro", "dev.kiro.desktop"), ("opencode", "ai.opencode.desktop"), ("perplexity", "ai.perplexity.macv3"),
        ("ollama", "com.electron.ollama"), ("lm-studio", "ai.elementlabs.lmstudio"), ("jan", "jan.ai.app"), ("msty", "app.msty.app"), ("chatwise", "app.chatwise"), ("cherry-studio", "com.kangfenmao.CherryStudio"),
    ]

    /// An app on this Mac: where it is, what it calls itself and whether it is open.
    public struct App: Equatable {
        public var id, bundle, name: String, path: String, open: Bool
        public init(id: String, bundle: String, name: String, path: String, open: Bool) { (self.id, self.bundle, self.name, self.path, self.open) = (id, bundle, name, path, open) }
    }

    /// Says of everyone whether their app is open, and adds the apps nobody wrote a feed for. `at`: where an agent's app is.
    public static func fill(_ agents: [Agent], with apps: [App], at place: (Agent) -> String?) -> [Agent] {
        var all = agents, seen: Set<String> = []
        func same(_ a: String?, _ b: String) -> Bool { a?.caseInsensitiveCompare(b) == .orderedSame }
        for i in all.indices where !all[i].loose {
            let a = all[i], p = place(a)
            // Where it is says it best. An app that was moved, or a feed that names none, is known by its bundle, its file name or its id. Never by the name it shows: anyone can use that.
            let ways: [(App) -> Bool] = [{ $0.path == p }, { same(a.app, $0.bundle) }, { same(a.app, (($0.path as NSString).lastPathComponent as NSString).deletingPathExtension) }, { $0.id == a.id }]
            if let k = ways.lazy.compactMap({ apps.first(where: $0) }).first { seen.insert(k.bundle); all[i].open = k.open }
        }
        var ids = Set(all.map(\.id))
        // A feed that took the id of an app it is not leaves that app its bundle to go by, and no two lines ever share an id.
        let new = apps.filter { !seen.contains($0.bundle) }.map { a in var id = ids.contains(a.id) ? a.bundle : a.id; while ids.contains(id) { id += "." }; ids.insert(id); var x = Agent(id: id, name: a.name, app: a.bundle); x.blind = true; x.found = true; x.open = a.open; return x }
        let end = all.firstIndex(where: \.loose) ?? all.count          // credits stay at the bottom
        all.insert(contentsOf: new, at: end); return all
    }
}
