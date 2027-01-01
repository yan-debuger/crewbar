import Foundation

/// For a while you picked, everyday things go through unasked. What is marked on its card is asked as ever, and so is what leaves this Mac for others to see, and whatever only names itself.
public enum Pass {
    /// What can be picked, in seconds: a sitting, a stretch of work, a day.
    public static let spans: [TimeInterval] = [3600, 3 * 3600, 24 * 3600]
    /// Over by itself. A time further off than anybody could have picked was not set from the menu, so it counts for nothing.
    public static func on(until: Date, now: Date = Date()) -> Bool { until > now && until.timeIntervalSince(now) <= (spans.max() ?? 0) + 60 }
    /// Only what carries no mark, and nothing goes out.
    public static func covers(_ ask: Ask, until: Date, now: Date = Date()) -> Bool { on(until: until, now: now) && ask.way == .click && ask.agent != "script" && !Habit.sends(ask.sort ?? "") }
    public static func name(_ span: TimeInterval) -> String { let h = Int((span / 3600).rounded()); return say(h == 1 ? "For 1 Hour" : "For \(h) Hours", "\(h) 小时") }
}
