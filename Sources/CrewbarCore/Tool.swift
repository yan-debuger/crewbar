import Darwin
import Foundation

/// The agents that live in a terminal: what they are called and where their makers put them.
public struct Tool: Equatable {
    public var id, name: String, app: String?, command: String
    init(id: String, name: String, app: String? = nil, command: String) { (self.id, self.name, self.app, self.command) = (id, name, app, command) }
    public static let all: [Tool] = [
        Tool(id: "claude", name: "Claude Code", app: "com.anthropic.claudefordesktop", command: "claude"), Tool(id: "codex", name: "Codex", app: "com.openai.codex", command: "codex"),
        Tool(id: "antigravity", name: "Antigravity", app: "com.google.antigravity", command: "agy"), Tool(id: "cursor", name: "Cursor", app: "com.todesktop.230313mzl4w4u92", command: "cursor-agent"),
        Tool(id: "gemini-cli", name: "Gemini CLI", command: "gemini"), Tool(id: "opencode", name: "OpenCode", app: "ai.opencode.desktop", command: "opencode"), Tool(id: "qwen-code", name: "Qwen Code", command: "qwen"),
        Tool(id: "copilot", name: "GitHub Copilot", command: "copilot"), Tool(id: "aider", name: "Aider", command: "aider"), Tool(id: "amp", name: "Amp", command: "amp"), Tool(id: "droid", name: "Droid", command: "droid"),
        Tool(id: "kiro", name: "Kiro", app: "dev.kiro.desktop", command: "kiro-cli"), Tool(id: "ollama", name: "Ollama", app: "com.electron.ollama", command: "ollama")]

    /// The ones whose own program says what is left. The others keep it to themselves.
    public static let telling: Set<String> = ["claude", "codex", "antigravity", "cursor"]

    /// An app opened from the Finder does not get the PATH of a terminal, so these are looked through one by one.
    public static func places(home: String) -> [String] {
        func each(_ folder: String, _ rest: String) -> [String] { inside(folder, home: home).map { "\(folder)/\($0)/\(rest)" } }          // newest first
        return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/bin", "\(home)/.bun/bin", "\(home)/.npm-global/bin", "\(home)/.volta/bin", "\(home)/.cargo/bin", "\(home)/.deno/bin", "\(home)/.claude/local",
                "\(home)/.opencode/bin", "\(home)/.amp/bin", "\(home)/.asdf/shims", "\(home)/.local/share/mise/shims", "\(home)/Library/pnpm"]
            + each("/etc/paths.d", "").flatMap { ((try? String(contentsOfFile: String($0.dropLast()), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }.filter { $0.hasPrefix("/") }
            + each("\(home)/.nvm/versions/node", "bin") + each("\(home)/.local/share/fnm/node-versions", "installation/bin") + each("\(home)/Library/Application Support/fnm/node-versions", "installation/bin")
    }
    /// What is in a folder, newest version first. Nothing when macOS would ask you about it.
    public static func inside(_ folder: String, home: String) -> [String] {
        guard quiet(folder, home: home) else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    }
    static let guarded = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Library/Mobile Documents", "Library/CloudStorage", ".Trash"]
    static let clouds = ["dropbox", "onedrive", "google drive", "googledrive", "icloud"]                                   // "OneDrive - Personal" and the like
    /// The words that start a program shut out of the folders macOS guards. Asked for a number, a program may still go through your skills, and links
    /// among them can lead to your desktop. macOS would then ask you to let Crewbar in, which has no business there. Shut out beforehand, nobody is asked.
    public static func fenced(home: String) -> [String] {
        let real = ClaudeLog.real(URL(fileURLWithPath: home)).path
        func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        var off = Set([home, real]).sorted().flatMap { h in guarded.map { "\(h)/\($0)" } } + ["/Volumes", "/Network"].filter { !real.hasPrefix($0 + "/") }
        // The rules go by where a file really is, so a cloud folder that is a link is shut at its other end too.
        for name in (try? FileManager.default.contentsOfDirectory(atPath: real)) ?? [] where clouds.contains(where: name.lowercased().hasPrefix) {
            let p = "\(real)/\(name)"; off.append(p)
            if let to = try? FileManager.default.destinationOfSymbolicLink(atPath: p), let end = end(of: to.hasPrefix("/") ? to : "\(real)/\(to)", home: home) { off.append(end) }          // no end: it leads to one that is shut already
        }
        return ["/usr/bin/sandbox-exec", "-p", "(version 1)(allow default)(deny file* (with no-log) " + off.map { "(subpath \(quoted($0)))" }.joined(separator: " ") + ")"]
    }
    /// Whether a path can be looked at without macOS asking you for permission. Links are followed by hand, and one that leads into your
    /// documents, a cloud folder or another disk is left alone before anything there is touched.
    public static func quiet(_ path: String, home: String) -> Bool { end(of: path, home: home) != nil }
    /// Where a path really ends, or nothing as soon as it comes to one of those folders.
    private static func end(of path: String, home: String) -> String? {
        let real = ClaudeLog.real(URL(fileURLWithPath: home)).path
        var rest = path.split(separator: "/").map(String.init), at = "", links = 0
        var off: [String] = guarded.map { "\(home)/\($0)" } + guarded.map { "\(real)/\($0)" }
        for disk in ["/Volumes", "/Network"] where !real.hasPrefix(disk + "/") { off.append(disk) }          // some people live on another disk
        while !rest.isEmpty {
            let next = rest.removeFirst()
            if next == "." { continue }; if next == ".." { at = (at as NSString).deletingLastPathComponent; if at == "/" { at = "" }; continue }
            let p = "\(at)/\(next)", all = p.lowercased(), low = all.hasPrefix("/system/volumes/data/") ? String(all.dropFirst(20)) : all
            if off.contains(where: { low == $0.lowercased() }) { return nil }
            let above = (low as NSString).deletingLastPathComponent
            if above == home.lowercased() || above == real.lowercased(), clouds.contains(where: next.lowercased().hasPrefix) { return nil }
            var to = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
            guard readlink(p, &to, Int(PATH_MAX)) > 0 else { at = p; continue }
            links += 1; guard links < 32 else { return nil }
            let t = String(cString: to); if t.hasPrefix("/") { at = "" }
            rest = t.split(separator: "/").map(String.init) + rest
        }
        return at.isEmpty ? "/" : at
    }
    /// Grok Build puts itself in the place of `cursor-agent` when it takes over. It is another program with another screen, so it is not asked.
    public static func isCursor(_ path: String) -> Bool { (ClaudeLog.real(URL(fileURLWithPath: path)).path as NSString).lastPathComponent.hasPrefix("cursor-agent") }
    /// `also`: the copy that came with its app, which is kept up to date. One left behind on the PATH may be years old.
    public func find(in places: [String], also: [String] = []) -> String? { every(in: places, also: also).first }
    public func every(in places: [String], also: [String] = [], home: String = NSHomeDirectory()) -> [String] {
        (also + places.map { $0 + "/" + command }).filter { guard Self.quiet($0, home: home) else { return false }; var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && !d.boolValue && FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// The commands that run right now under this account. A script goes by its own name, not by the name of what runs it.
    /// With where they are, when they say so: that is how one in an unusual place is found.
    public static func running() -> [String: String] {
        var ids = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&ids, Int32(ids.count * MemoryLayout<Int32>.size))), wanted = Set(all.map(\.command))
        var found: [String: String] = [:], buffer = [CChar](repeating: 0, count: 1 << 18)
        for pid in ids.prefix(max(0, n)) where pid > 0 {
            var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = buffer.count
            guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { continue }          // somebody else's
            // A count, the program's path, then the words it was started with. Only the first two words are looked at.
            let words = buffer[4..<min(size, 4096)].split(separator: 0, maxSplits: 4).prefix(3).map { String(decoding: $0.map(UInt8.init(bitPattern:)), as: UTF8.self) }
            for w in words where !w.contains(".app/Contents/") { let name = (w as NSString).lastPathComponent; if wanted.contains(name), found[name]?.hasPrefix("/") != true { found[name] = w } }
        }
        return found
    }

    /// Adds the ones that were found without a line of their own, and says of the others that they are open when their command runs.
    public static func fill(_ agents: [Agent], with here: Set<String>, running: Set<String>) -> [Agent] {
        var all = agents
        for t in Tool.all where here.contains(t.id) {
            let on = running.contains(t.command)
            if let i = all.firstIndex(where: { $0.id == t.id }) { if t.id != "claude", on || all[i].open == nil { all[i].open = on }; continue }          // Claude Code says by itself what it is doing
            var a = Agent(id: t.id, name: t.name, app: t.app); a.blind = true; a.found = true; a.open = on
            all.insert(a, at: t.id == "claude" ? 0 : all.firstIndex(where: \.loose) ?? all.count)
        }
        return all
    }
}
