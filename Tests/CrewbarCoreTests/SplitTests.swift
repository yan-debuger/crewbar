import XCTest
@testable import CrewbarCore

/// Whatever the splitter accepts has to come apart the same way in the real shells.
final class SplitTests: XCTestCase {
    struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s } }

    func testSameWordsAsBashAndZsh() throws {
        var dice = Dice(s: 20261226), cases: [(String, [String])] = [], tried = 0
        let bits = ["a", "b", "-", "=", " ", " ", "'", "'", "\"", "\"", "\\", "\\'", "/", ".", "*", "~x", "%", "@", ":", ",", "+", "é", "你", "2>&1", ">/dev/null", "#", "!", "?", "[", "{", "a,b}", "^", "$", "`", "-f"]
        while cases.count < 3000, tried < 400_000 {
            tried += 1
            let s = (0..<Int.random(in: 1...9, using: &dice)).map { _ in bits.randomElement(using: &dice)! }.joined()
            guard !s.contains("="), !s.contains("~"), let p = Familiar.split("echo " + s), p.count == 1 else { continue }          // zsh reads =a as a path, which only fails
            cases.append((s, Array(p[0].dropFirst())))
        }
        XCTAssertEqual(cases.count, 3000)
        let script = "w() { { printf '%s\\001' \"$@\"; printf '\\002'; } >&3; }\n" + cases.map { "w x " + $0.0 }.joined(separator: "\n") + "\n"
        for shell in [["/bin/bash", "--norc", "-s"], ["/bin/zsh", "-f", "-s"]] {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
            try (shell[0].contains("zsh") ? "setopt no_glob\n" + script : "set -f\n" + script).write(to: dir.appendingPathComponent(".in"), atomically: true, encoding: .utf8)
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.currentDirectoryURL = dir
            p.arguments = ["-c", shell.joined(separator: " ") + " < .in 3> .out > /dev/null 2>&1"]; p.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
            try p.run(); p.waitUntilExit()
            let out = try String(contentsOf: dir.appendingPathComponent(".out"), encoding: .utf8).components(separatedBy: "\u{2}").dropLast()
            XCTAssertEqual(out.count, cases.count, shell[0])
            for (o, c) in zip(out, cases) { XCTAssertEqual(Array(o.components(separatedBy: "\u{1}").dropLast().dropFirst()), c.1, "\(shell[0]): \(c.0)") }
        }
    }
}
