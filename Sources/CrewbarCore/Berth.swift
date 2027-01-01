import CoreGraphics

/// Where the floating rings stay: at a side of the screen, or wherever you let go of them. Kept as parts of the screen, so it still fits when the screen changes.
public struct Berth: Codable, Equatable {
    public enum Side: String, Codable { case left, right }
    public static let gap: CGFloat = 8, near: CGFloat = 40                     // from the side, and how close counts as meaning it
    public var side: Side?, x: Double, y: Double                              // 0 is left and bottom, 1 is right and top
    public init(side: Side?, x: Double, y: Double) { (self.side, self.x, self.y) = (side, x, y) }
    public static let first = Berth(side: .right, x: 1, y: 0.5)

    /// Let go here, in this room.
    public init(_ r: CGRect, in room: CGRect) {
        func part(_ at: CGFloat, _ low: CGFloat, _ span: CGFloat) -> Double { span > 0 ? min(max((at - low) / span, 0), 1) : 0.5 }
        side = r.minX - room.minX < Self.near ? .left : room.maxX - r.maxX < Self.near ? .right : nil
        x = part(r.minX, room.minX + Self.gap, room.width - r.width - Self.gap * 2)
        y = part(r.minY, room.minY + Self.gap, room.height - r.height - Self.gap * 2)
    }
    /// Always whole on the screen, whatever its size is now.
    public func rect(_ size: CGSize, in room: CGRect) -> CGRect {
        let x = side == .left ? 0 : side == .right ? 1 : x, wide = max(0, room.width - size.width - Self.gap * 2), high = max(0, room.height - size.height - Self.gap * 2)
        return CGRect(x: (room.minX + Self.gap + wide * x).rounded(), y: (room.minY + Self.gap + high * y).rounded(), width: size.width, height: size.height)
    }
    /// A card hangs from its top edge and grows downwards. Let go with its top left corner here.
    public init(corner: CGPoint, width: CGFloat, in room: CGRect) { self.init(CGRect(x: corner.x, y: corner.y, width: width, height: 0), in: room) }
    /// Where that corner goes now, so that all of the card is on the screen however tall it has become.
    public func corner(width: CGFloat, height: CGFloat, in room: CGRect) -> CGPoint {
        let r = rect(CGSize(width: width, height: 0), in: room)
        return CGPoint(x: r.minX, y: min(max(r.minY, room.minY + Self.gap + height), room.maxY - Self.gap).rounded())
    }
    /// A panel let go with the hand at a side leaves the rings there on their own: their top where the panel's was, and all of them on the screen. Let go anywhere else, nothing.
    /// The hand decides, not the panel's edge: under the icon the panel already hangs that close to the side, and a slip would fold it.
    public static func folded(_ panel: CGRect, hand: CGFloat, to size: CGSize, in room: CGRect) -> CGRect? {
        guard let side: Side = hand - room.minX < near ? .left : room.maxX - hand < near ? .right : nil else { return nil }
        let there = CGRect(x: side == .left ? room.minX : room.maxX - size.width, y: panel.maxY - size.height, width: size.width, height: size.height)
        return Berth(there, in: room).rect(size, in: room)
    }
    /// The rings pulled back up under the icon, where the panel hangs: they go back into it. A side comes first.
    public static func back(_ rings: CGRect, under panel: CGRect, in room: CGRect) -> Bool {
        Berth(rings, in: room).side == nil && rings.midX > panel.minX && rings.midX < panel.maxX && panel.maxY - rings.maxY < near
    }
    /// It can only slip away over a side that is really the end: no Dock there, and no other screen.
    public static func ends(_ side: Side, of screen: CGRect, room: CGRect, others: [CGRect]) -> Bool {
        let at = side == .left ? screen.minX : screen.maxX
        guard abs((side == .left ? room.minX : room.maxX) - at) < 6 else { return false }
        return !others.contains { abs((side == .left ? $0.maxX : $0.minX) - at) < 2 && $0.minY < screen.maxY && $0.maxY > screen.minY }
    }
}
