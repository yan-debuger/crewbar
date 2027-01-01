import Foundation

/// Adds one line of ours to a settings file and takes out that same line, leaving every other character as it was.
public enum Hookup {
    public enum Trouble: Error { case unreadable }
    /// permission: when it asks for your OK. start: before every shell command, to wait for its turn.
    public enum Event: String, CaseIterable { case permission = "PermissionRequest", start = "PreToolUse" }
    /// Written by us and nobody else: from the first word to the last.
    static func isOurs(_ json: Substring) -> Bool {
        guard let c = (try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)) as? String else { return false }
        return c.hasPrefix("test -x '") && c.contains("/crewbar-ask' && '") && c.hasSuffix(" || true")
    }

    public static func isOn(_ text: String, _ event: Event = .permission) -> Bool { (try? ours(Node.read(text), text, event)) != nil }

    public static func command(_ helper: String, for agent: String, _ event: Event = .permission) -> String {
        let p = "'" + helper.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "test -x \(p) && \(p) \(event == .start ? "--hold " : "")\(agent) || true"          // if Crewbar has been thrown away, nothing happens
    }

    /// Whether Codex has been told to trust every line of ours. It keeps that in config.toml, by file, event and place, and runs nothing it was not told to. A file that cannot be read holds nothing of ours to trust.
    public static func trusted(_ hooks: String, file: String, config: String) -> Bool {
        guard let all = ((try? JSONSerialization.jsonObject(with: Data(hooks.utf8))) as? [String: Any])?["hooks"] as? [String: Any] else { return true }
        for (e, name) in [(Event.permission, "permission_request"), (.start, "pre_tool_use")] {
            for (i, group) in (all[e.rawValue] as? [[String: Any]] ?? []).enumerated() {
                for (j, hook) in (group["hooks"] as? [[String: Any]] ?? []).enumerated() {
                    guard let c = hook["command"] as? String, isOurs(Substring(quoted(c))) else { continue }
                    guard isTrusted("[hooks.state.\"\(file):\(name):\(i):\(j)\"]", config) else { return false }
                }
            }
        }
        return true
    }

    private static func isTrusted(_ heading: String, _ config: String) -> Bool {
        let lines = config.replacingOccurrences(of: "\u{FEFF}", with: "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let at = lines.firstIndex(of: heading) else { return false }
        return lines[(at + 1)...].prefix { !$0.hasPrefix("[") }.contains { l in let p = l.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }; return p.count == 2 && p[0] == "trusted_hash" && p[1].count > 2 }
    }

    /// As it stands in the file.
    public static func quoted(_ s: String) -> String { String(data: try! JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes]), encoding: .utf8)! }

    public static func add(_ command: String, to text: String, _ event: Event = .permission) throws -> String {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return try add(command, to: "{\n}\n", event) }
        let root = try Node.read(text); if try ours(root, text, event) != nil { return text }
        let entry = "{\(event == .start ? "\"matcher\": \"Bash\", " : "")\"hooks\": [{\"type\": \"command\", \"command\": \(quoted(command)), \"timeout\": 600\(event == .start ? ", \"statusMessage\": \"Waiting for its turn (Crewbar)\"" : "")}]}"
        func put(_ s: String, into n: Node, by indent: String) -> String {
            var t = text; t.insert(contentsOf: "\n\(indent)\(s)\(n.kids.isEmpty ? "" : ",")", at: text.index(after: n.range.lowerBound)); return t
        }
        guard root.isObject else { throw Trouble.unreadable }
        let new: String
        if let hooks = root["hooks"] {
            guard hooks.isObject else { throw Trouble.unreadable }
            if let list = hooks[event.rawValue] { guard list.isArray else { throw Trouble.unreadable }; 
                // Last in line: Codex remembers trust by place, and the ones already there keep theirs.
                if let last = list.kids.last { var t = text; t.insert(contentsOf: ",\n      \(entry)", at: last.range.upperBound); new = t } else { new = put(entry, into: list, by: "      ") } }
            else { new = put("\"\(event.rawValue)\": [\(entry)]", into: hooks, by: "    ") }
        } else { new = put("\"hooks\": {\"\(event.rawValue)\": [\(entry)]}", into: root, by: "  ") }
        guard isOn(new, event), try same(remove(from: new, event), text) else { throw Trouble.unreadable }
        return new
    }

    public static func remove(from text: String, _ event: Event = .permission) throws -> String {
        guard let path = try ours(Node.read(text), text, event) else { return text }
        var t = text
        // Whatever would be left empty goes along.
        let level = path.last { $0.parent.kids.count > 1 } ?? path[0]
        let kids = level.parent.kids, i = level.at
        let from = i > 0 ? kids[i - 1].range.upperBound : text.index(after: level.parent.value.lowerBound)
        let to = i == 0 && kids.count > 1 ? text.index(after: text[kids[0].range.upperBound...].firstIndex(of: ",")!) : kids[i].range.upperBound
        t.removeSubrange(from..<to)
        _ = try Node.read(t)
        return t
    }

    /// The same settings. An empty list of hooks is no hooks.
    private static func same(_ a: String, _ b: String) throws -> Bool {
        func v(_ s: String) throws -> NSObject? {
            guard var d = try JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return nil }
            if var h = d["hooks"] as? [String: Any] { for e in Event.allCases where (h[e.rawValue] as? [Any])?.isEmpty == true { h[e.rawValue] = nil }; d["hooks"] = h.isEmpty ? nil : h }
            return d as NSDictionary
        }
        return try v(a) == v(b)
    }

    /// The way down to our line: hooks, the event, the entry, its hooks, the hook.
    private static func ours(_ root: Node, _ text: String, _ event: Event) throws -> [(parent: Node, at: Int)]? {
        guard let h = root.kids.firstIndex(where: { $0.key == "hooks" }), let p = root.kids[h].kids.firstIndex(where: { $0.key == event.rawValue }) else { return nil }
        let hooks = root.kids[h], list = hooks.kids[p]
        for (i, e) in list.kids.enumerated() {
            guard let k = e.kids.firstIndex(where: { $0.key == "hooks" }) else { continue }
            for (j, one) in e.kids[k].kids.enumerated() where one["command"].map({ isOurs(text[$0.value]) }) == true {
                var way = [(root, h), (hooks, p), (list, i)]
                if e.kids[k].kids.count > 1 { way.append((e.kids[k], j)) }          // shares an entry with somebody else's
                return way
            }
        }
        return nil
    }

    /// Just enough of a JSON reader to know where everything stands.
    final class Node {
        var range: Range<String.Index>, value: Range<String.Index>, key: String?, kids: [Node] = [], open: Character
        init(_ r: Range<String.Index>, _ c: Character) { range = r; value = r; open = c }
        var isObject: Bool { open == "{" }
        var isArray: Bool { open == "[" }
        subscript(_ k: String) -> Node? { kids.first { $0.key == k }.map { n in let v = Node(n.value, n.open); v.kids = n.kids; return v } }

        static func read(_ s: String) throws -> Node {
            guard (try? JSONSerialization.jsonObject(with: Data(s.utf8))) != nil else { throw Trouble.unreadable }          // so below it is known to be sound
            var i = s.startIndex
            func space() { while i < s.endIndex, s[i].isWhitespace || s[i] == "\u{FEFF}" { i = s.index(after: i) } }
            func string() { i = s.index(after: i); while s[i] != "\"" { if s[i] == "\\" { i = s.index(after: i) }; i = s.index(after: i) }; i = s.index(after: i) }
            func value() -> Node {
                space(); let from = i, c = s[i], n = Node(from..<from, c)
                if c == "{" || c == "[" {
                    i = s.index(after: i); space()
                    while s[i] != "}", s[i] != "]" {
                        let start = i; var key: String?
                        if c == "{" { string(); key = (try? JSONSerialization.jsonObject(with: Data(s[start..<i].utf8), options: .fragmentsAllowed)) as? String; space(); i = s.index(after: i) }
                        let v = value(); v.key = key; v.value = v.range; v.range = start..<v.range.upperBound; n.kids.append(v)
                        space(); if s[i] == "," { i = s.index(after: i); space() }
                    }
                    i = s.index(after: i)
                } else if c == "\"" { string() } else { while i < s.endIndex, !",]}".contains(s[i]), !s[i].isWhitespace { i = s.index(after: i) } }
                n.range = from..<i; n.value = n.range; return n
            }
            return value()
        }
    }
}
