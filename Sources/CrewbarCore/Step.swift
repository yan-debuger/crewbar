import Foundation

/// Follows the Mac: whichever of the two languages comes first in its list, English when neither does.
public let chinese = readsChinese(Locale.preferredLanguages)
func readsChinese(_ list: [String]) -> Bool { list.first { $0.hasPrefix("zh") || $0.hasPrefix("en") }?.hasPrefix("zh") ?? false }
public func say(_ en: String, _ zh: String) -> String { chinese ? zh : en }

/// What a session is doing right now, in a few plain words.
enum Step {
    /// A long name must not push out what it is waiting for. Chinese letters are twice as wide.
    static func short(_ name: String) -> String {
        var room = 24
        for i in name.indices { room -= name[i].unicodeScalars.first!.value > 0x2E7F ? 2 : 1; if room < 0 { return name[..<i].trimmingCharacters(in: .whitespaces) + "…" } }
        return name
    }

    static let thinking = say("Thinking", "正在思考"), writing = say("Writing", "正在写回复")
    static func left(_ n: Int) -> String { say(n == 1 ? "1 subagent still running" : "\(n) subagents still running", "\(n) 个子代理正在运行") }
    static func with(_ n: Int) -> String { say(n == 1 ? ", 1 subagent" : ", \(n) subagents", "，\(n) 个子代理") }

    static func of(tool: String, input: [String: Any]) -> String {
        let file = (input["file_path"] as? String).map { " " + ($0 as NSString).lastPathComponent } ?? ""
        switch tool {
        case "Bash": return say("Running ", "正在运行 ") + command(input["command"] as? String ?? "")
        case "Edit", "Write", "NotebookEdit": return say("Editing", "正在编辑") + file
        case "Read": return say("Reading", "正在读取") + file
        case "Grep", "Glob": return say("Searching files", "正在查找文件")
        case "WebSearch", "WebFetch": return say("Looking online", "正在搜索网页")
        case "Agent", "Task", "Workflow": return say("Starting subagents", "正在启动子代理")
        case "AskUserQuestion", "ExitPlanMode": return say("Waiting for you", "等待回复")
        default:
            let low = tool.lowercased()
            if low.contains("browser") || low.contains("chrome") { return say("Using the browser", "正在使用浏览器") }
            return say("Using a tool", "正在使用工具")
        }
    }

    /// Only the program's name: arguments can hold private things, so nothing after the first quote or substitution counts.
    static func command(_ line: String) -> String {
        let skip: Set<String> = ["cd", "export", "source", "set", "sudo", "env", "echo", "sleep", "do", "then", "for", "if", "while", "mkdir"]
        let plain = line.prefix { !"'\"`$(<\\".contains($0) }
        for piece in plain.components(separatedBy: CharacterSet(charactersIn: "\n;&|")) {
            guard let w = piece.split(separator: " ").first(where: { !$0.contains("=") }).map(String.init), !skip.contains(w) else { continue }
            let name = (w as NSString).lastPathComponent
            if name.range(of: #"^[A-Za-z][\w.+-]{0,23}$"#, options: .regularExpression) != nil { return name }
        }
        return say("a command", "命令")
    }
}
