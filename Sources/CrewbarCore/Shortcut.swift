import Foundation

/// A key that answers a card. 1 allows and 0 does not, until you pick others.
public struct Shortcut: Equatable {
    public struct Mods: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Mods(rawValue: 1), option = Mods(rawValue: 2), shift = Mods(rawValue: 4), command = Mods(rawValue: 8) }
    public let code: Int, mods: Mods, label: String                       // which key, what is held with it, and what is printed on it
    public static let yes = Shortcut(code: 18, label: "1"), no = Shortcut(code: 29, label: "0")

    private static let row = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25], pad = [82, 83, 84, 85, 86, 87, 88, 89, 91, 92]          // 0 to 9, above the letters and on the number pad
    private static let function = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]          // F1 to F20
    public init(code: Int, mods: Mods = [], label: String) {
        let digit = Self.pad.firstIndex(of: code)          // the same digit, wherever it is
        self.code = digit.map { Self.row[$0] } ?? code; self.mods = mods
        self.label = digit.map(String.init) ?? Self.function.firstIndex(of: code).map { "F\($0 + 1)" } ?? label.uppercased()
    }
    /// Every key that is this one: a digit is on the keyboard twice.
    public var codes: [Int] { Self.row.firstIndex(of: code).map { [code, Self.pad[$0]] } ?? [code] }
    /// As the system writes it.
    public var name: String { (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "") + (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + label }
    /// A key that also writes something: it has to stay out of the way of whoever is typing.
    public var writes: Bool { mods.isDisjoint(with: [.control, .command]) && !Self.function.contains(code) }
    public func hears(_ code: Int, _ mods: Mods) -> Bool { codes.contains(code) && self.mods == mods }

    /// Why this one cannot be picked. The keys the panel is steered with stay what they are, and Command by itself belongs to the app in front.
    public var refused: String? {
        if [36, 76, 48, 49, 51, 53, 117, 123, 124, 125, 126, 115, 116, 119, 121].contains(code) || label.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty { return say("That key already has a use here. Pick another.", "这个键已经有用处了，换一个。") }
        if mods.contains(.command), mods.isDisjoint(with: [.control, .option]) { return say("Other apps use ⌘ with a key. Add ⌃ or ⌥.", "⌘ 加一个键是别的 App 常用的，再加上 ⌃ 或 ⌥。") }
        return nil
    }

    /// Kept as one line. An empty one means there is none, and anything unreadable is as if nothing had been picked.
    public var line: String { "\(code) \(mods.rawValue) \(label)" }
    public static func read(_ line: String?, or usual: Shortcut) -> Shortcut? {
        guard let line else { return usual }; if line.isEmpty { return nil }
        let p = line.split(separator: " ", maxSplits: 2).map(String.init)
        guard p.count == 3, let c = Int(p[0]), (0...127).contains(c), let m = Int(p[1]), (0...15).contains(m), p[2].count <= 3 else { return usual }
        let s = Shortcut(code: c, mods: Mods(rawValue: m), label: p[2]); return s.refused == nil ? s : usual
    }

    /// How long the keyboard has to be still before a key that writes is taken for an answer.
    public static let still: TimeInterval = 2
    /// Whether it counts now. The card has to have been there for a moment, and nobody may be typing: what was pressed last was an answer to a card, or was a while ago.
    public func counts(age: TimeInterval, lastKey: Date, lastAnswer: Date, now: Date = Date()) -> Bool {
        guard writes else { return true }
        return age >= 0.7 && (lastKey <= lastAnswer + 0.2 || now.timeIntervalSince(lastKey) >= Self.still)
    }
}
