import Darwin

/// Run by an agent when it is about to ask for permission. Passes the question to Crewbar and the answer back.
/// Says nothing when Crewbar is not open or does not answer, and then the usual prompt decides.
///     crewbar-ask <agent>                          the PermissionRequest hook: JSON in, JSON out
///     crewbar-ask --hold <agent>                   the PreToolUse hook: waits for a turn and says nothing, so it neither allows nor refuses
///     crewbar-ask --run <name> <program> [words]   for scripts: runs exactly what was allowed, or ends with 126 (not allowed) or 125 (nobody answered)
signal(SIGPIPE, SIG_IGN)
func all(_ fd: Int32, _ most: Int) -> [UInt8] {
    var got: [UInt8] = [], block = [UInt8](repeating: 0, count: 65536)
    while got.count < most { let n = read(fd, &block, block.count); if n > 0 { got += block[..<n] } else if n == 0 || errno != EINTR { break } }
    return got
}
func send(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
    var at = 0
    while at < bytes.count { let n = bytes[at...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }; if n > 0 { at += n } else if errno != EINTR { return false } }
    return true
}
func json(_ s: String) -> String {
    "\"" + s.unicodeScalars.map { u in u == "\"" || u == "\\" ? "\\\(u)" : u.value < 32 ? "\\u00" + (u.value < 16 ? "0" : "") + String(u.value, radix: 16) : String(u) }.joined() + "\""
}
/// The way a shell would have to be given it, so what is shown is what runs.
func quoted(_ s: String) -> String {
    let plain = !s.isEmpty && s.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || "_-./:=@%+,".unicodeScalars.contains($0) }
    return plain ? s : "'" + s.split(separator: "'", omittingEmptySubsequences: false).joined(separator: "'\\''") + "'"
}
let words = CommandLine.arguments, script = words.count > 1 && words[1] == "--run", hold = words.count > 2 && words[1] == "--hold", silent: Int32 = script ? 125 : 0
guard words.count > (script ? 3 : 1), let home = getpwuid(getuid())?.pointee.pw_dir else { exit(silent) }
var here = [CChar](repeating: 0, count: Int(PATH_MAX)); getcwd(&here, here.count)
let question = !script ? all(0, 4 << 20) : Array("""
    {"hook_event_name": "PermissionRequest", "name": \(json(words[2])), "cwd": \(json(String(decoding: here.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))), "tool_name": "Bash", "tool_input": {"command": \(json(words[3...].map(quoted).joined(separator: " ")))}}
    """.utf8)
var to = sockaddr_un(); to.sun_family = sa_family_t(AF_UNIX)
let path = Array((String(cString: home) + "/Library/Application Support/Crewbar/ask.sock").utf8), room = MemoryLayout.size(ofValue: to.sun_path)
guard path.count < room else { exit(silent) }
withUnsafeMutableBytes(of: &to.sun_path) { $0.copyBytes(from: path) }
let line = socket(AF_UNIX, SOCK_STREAM, 0)
guard withUnsafePointer(to: &to, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(line, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0 else { exit(silent) }
// Who asks and how long the question is, then the question. The line stays open, so Crewbar notices when we are gone.
guard send(line, Array("\(script ? "script" : hold ? "hold:" + words[2] : words[1]) \(question.count)\n".utf8) + question) else { exit(silent) }
if hold {          // told to wait within two seconds, or it goes ahead: a Crewbar that cannot answer holds nobody up
    var p = pollfd(fd: line, events: Int16(POLLIN), revents: 0), first: UInt8 = 0
    if poll(&p, 1, 2000) > 0, read(line, &first, 1) == 1, first == UInt8(ascii: "w") { _ = all(line, 1) }
    exit(0)
}
let answer = all(line, 1 << 20)
if !script { _ = send(1, answer); exit(0) }
let said = String(decoding: answer, as: UTF8.self)
guard said.contains("\"behavior\":\"allow\"") else { exit(said.contains("\"behavior\":\"deny\"") ? 126 : silent) }
signal(SIGPIPE, SIG_DFL)
var argv = words[3...].map { strdup($0) } + [nil]
execvp(argv[0], &argv)
perror(words[3]); exit(127)
