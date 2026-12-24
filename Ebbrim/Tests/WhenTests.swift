import Foundation

func whenTests() {
    let now = utc("2026-12-15T12:00:00Z")
    let h: TimeInterval = 3600, d: TimeInterval = 24 * 3600
    func phrase(_ t: TimeInterval) -> String { When.phrase(now.addingTimeInterval(t), now: now) }

    run("testResetCountsDownWithinThreeDays") {
        expect(phrase(2 * h + 15 * 60) == "in 2h 15m", phrase(2 * h + 15 * 60))
        expect(phrase(d + 5 * h) == "in 1d 5h", phrase(d + 5 * h))
        expect(phrase(3 * d - 60) == "in 2d 23h", phrase(3 * d - 60))
        expect(phrase(2 * d) == "in 2d", phrase(2 * d))
        expect(phrase(-60) == "in 1m", "past reset: \(phrase(-60))")
    }
    run("testResetNamesTheDayFromThreeDays") {
        // 3 days after a Tuesday. The clock time depends on the Mac's time zone.
        for t in [3 * d, 5 * d] {
            let s = phrase(t)
            expect(s.hasPrefix("on ") && (s.hasSuffix("am") || s.hasSuffix("pm")), s)
        }
        expect(When.reset(now.addingTimeInterval(2 * d + 4 * h), now: now) == "2d 4h", "weekly row, near")
        expect(!When.reset(now.addingTimeInterval(5 * d), now: now).hasPrefix("on"), "weekly row, far")
    }
    run("testSessionLineNeverSaysWeekly") {
        let near = When.sessionLine(usedPercent: 2, resetsAt: now.addingTimeInterval(d + 8 * h), now: now)
        expect(near == "Session resets in 1d 8h", near)
        let full = When.sessionLine(usedPercent: 100, resetsAt: now.addingTimeInterval(5 * d), now: now)
        expect(full == "Session limit reached", full)
        let far = When.sessionLine(usedPercent: 2, resetsAt: now.addingTimeInterval(5 * d), now: now)
        expect(far.hasPrefix("Session resets on ") && !far.contains("Weekly"), far)
    }
}
