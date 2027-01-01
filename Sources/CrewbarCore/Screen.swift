import Foundation

/// What a terminal shows at this moment, worked out from all that was written to it. Text that has been wiped or drawn over is gone, as it is for you.
/// Knows what the few programs we ask make use of: moving, wiping, scrolling. Colours are dropped.
struct Screen {
    static let rows = 50, columns = 160                                   // the size we tell the program
    private(set) var cells = Array(repeating: Array(repeating: Character(" "), count: Screen.columns), count: Screen.rows)
    private var row = 0, column = 0, kept = (0, 0)

    init(_ out: Data) {
        let all = Array(String(decoding: out, as: UTF8.self).unicodeScalars); var i = 0
        while i < all.count {
            let c = all[i]; i += 1
            switch c {
            case "\r": column = 0
            case "\n": down()
            case "\u{8}": column = max(0, column - 1)
            case "\t": column = min(Self.columns - 1, (column / 8 + 1) * 8)
            case "\u{1B}":
                guard i < all.count else { return }
                let kind = all[i]; i += 1
                if kind == "[" {
                    var words = ""; while i < all.count, !("@"..."~" ~= all[i]) { words.unicodeScalars.append(all[i]); i += 1 }
                    guard i < all.count else { return }          // cut off in the middle: the rest is on its way
                    act(all[i], words); i += 1
                } else if "]P_^X".unicodeScalars.contains(kind) {          // a title or the like, up to its end
                    while i < all.count, all[i] != "\u{7}", all[i] != "\u{1B}" { i += 1 }
                    if i < all.count { i += all[i] == "\u{1B}" ? 2 : 1 }
                } else if "()*+#% ".unicodeScalars.contains(kind) { i += 1 }
                else if kind == "7" { kept = (row, column) } else if kind == "8" { (row, column) = kept } else if kind == "M" { row = max(0, row - 1) } else if kind == "c" { wipe(0, 0, Self.rows - 1, Self.columns - 1); (row, column) = (0, 0) }
            default:
                guard c.value >= 32, c.value != 127, c.properties.generalCategory != .nonspacingMark, c.value != 0x200D else { continue }
                if column == Self.columns { column = 0; down() }
                cells[row][column] = Character(c); column += 1
                if c.properties.isEmojiPresentation || 0x2E80...0xA4CF ~= c.value || 0xAC00...0xD7A3 ~= c.value || 0xFF00...0xFF60 ~= c.value, column < Self.columns { cells[row][column] = " "; column += 1 }          // two cells wide
            }
        }
    }
    private mutating func down() { if row == Self.rows - 1 { cells.removeFirst(); cells.append(Array(repeating: " ", count: Self.columns)) } else { row += 1 } }
    private mutating func wipe(_ r: Int, _ c: Int, _ r2: Int, _ c2: Int) {
        for y in r...max(r, r2) { for x in (y == r ? min(c, Self.columns - 1) : 0)...(y == r2 ? min(c2, Self.columns - 1) : Self.columns - 1) { cells[y][x] = " " } }
    }
    private mutating func act(_ what: Unicode.Scalar, _ words: String) {
        let own = words.first.map { "?<=>".contains($0) } == true, n = (own ? String(words.dropFirst()) : words).split(separator: ";", omittingEmptySubsequences: false).map { min(Int($0) ?? 0, 9999) }
        let a = n.first ?? 0, step = max(1, a)
        if own { if what == "h", n.contains(1049) || n.contains(47) { wipe(0, 0, Self.rows - 1, Self.columns - 1); (row, column) = (0, 0) }; return }
        switch what {
        case "A": row = max(0, row - step)
        case "B": row = min(Self.rows - 1, row + step)
        case "C": column = min(Self.columns - 1, column + step)
        case "D": column = max(0, min(column, Self.columns - 1) - step)
        case "E": row = min(Self.rows - 1, row + step); column = 0
        case "F": row = max(0, row - step); column = 0
        case "G": column = min(Self.columns, step) - 1
        case "H", "f": row = min(Self.rows, step) - 1; column = min(Self.columns, max(1, n.count > 1 ? n[1] : 1)) - 1
        case "J": if a == 0 { wipe(row, column, Self.rows - 1, Self.columns - 1) } else if a == 1 { wipe(0, 0, row, column) } else { wipe(0, 0, Self.rows - 1, Self.columns - 1) }
        case "K": wipe(row, a == 0 ? column : 0, row, a == 1 ? column : Self.columns - 1)
        case "s": kept = (row, column)
        case "u": (row, column) = kept
        default: break
        }
    }
    /// Line by line, without the blanks and the frame around them.
    var lines: [String] { cells.map { String($0).trimmingCharacters(in: Self.edge) } }
    private static let edge = CharacterSet(charactersIn: " │┃|")
}
