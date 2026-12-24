import Foundation

/// How the cards say when something happens.
///
/// Rule for resets: closer than `countdownWithin` (3 days) it is a countdown,
/// "2d 4h", because a weekday makes you do the sum; further out it is the
/// day, "Wed 8:00pm". Use `reset` / `phrase` for any new reset text.
enum When {
    static let countdownWithin: TimeInterval = 3 * 24 * 3600

    /// "2h 14m" / "2d 4h" within 3 days, "Wed 8:00pm" further out.
    static func reset(_ d: Date, now: Date) -> String {
        let t = d.timeIntervalSince(now)
        return t < countdownWithin ? long(max(0, t)) : day.string(from: d)
    }
    /// The same inside a sentence: "in 2d 4h" / "on Wed 8:00pm".
    static func phrase(_ d: Date, now: Date) -> String {
        (d.timeIntervalSince(now) < countdownWithin ? "in " : "on ") + reset(d, now: now)
    }
    /// The card's line under the name. The window the card is about is always
    /// "Session", also on Max 20x, where that window is the week.
    static func sessionLine(usedPercent: Double, resetsAt: Date, now: Date) -> String {
        usedPercent >= 100 ? "Session limit reached" : "Session resets \(phrase(resetsAt, now: now))"
    }
    /// A moment in time: "6:40pm" / "Mon 5pm".
    static func at(_ d: Date, now: Date) -> String {
        d.timeIntervalSince(now) < 20 * 3600 ? time.string(from: d) : dayHour.string(from: d)
    }

    /// compact(), with days past a day: "1d 23h".
    static func long(_ t: TimeInterval) -> String {
        guard t >= 24 * 3600 else { return compact(t, floor: 60) }
        let d = Int(t) / 86400, h = (Int(t) % 86400) / 3600
        return h == 0 ? "\(d)d" : "\(d)d \(h)h"
    }
    /// 45s→"1m", 50m→"50m", 1h03→"1h", 2h15→"2h 15m"
    static func compact(_ t: TimeInterval, floor: TimeInterval) -> String {
        let s = max(t, floor)
        let h = Int(s) / 3600, m = (Int(s) % 3600) / 60
        if h == 0 { return "\(max(1, m))m" }
        return m < 5 ? "\(h)h" : "\(h)h \(m)m"
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format; f.amSymbol = "am"; f.pmSymbol = "pm"
        return f
    }
    private static let dayHour = formatter("EEE ha")
    private static let day = formatter("EEE h:mma")
    private static let time = formatter("h:mma")
}
