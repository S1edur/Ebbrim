import SwiftUI

/// How the tucked-away notch looks and moves: one shape, one gray light. What
/// it has to say is told by the way the light moves, never by a color.
struct CurveLook: Codable, Equatable {
    /// How long the swell lies along the edge, and how far it reaches in.
    var length = 90.0
    var depth = 12.0
    /// How much of the top is flat: 0 = round, 0.5 = half of the length.
    var flat = 0.3
    /// The light: how far it comes down from the top of the swell, how soft it
    /// ends, how early it lets go of the rim on the way to both ends.
    var reach = 0.7
    var soft = 6.0
    var fade = 12.0

    /// The line along the top of the swell; it never moves. `fade` = the share
    /// of it, from the ends in, over which it melts away. No brightness = no line.
    struct Line: Codable, Equatable {
        var width: Double
        var bright: Double
        var fade: Double
    }
    var line = Line(width: 1, bright: 0.25, fade: 0.9)

    /// One state's light. `low` = what stays of it at its dimmest (for the
    /// passing light: around it), `seconds` = one breath, or one pass.
    struct Motion: Codable, Equatable {
        var bright: Double
        var low: Double
        var seconds: Double
    }
    var quiet = 0.4
    var working = Motion(bright: 0.45, low: 0.35, seconds: 2.6)
    var waiting = Motion(bright: 0.5, low: 0.7, seconds: 2.2)
    var limit = Motion(bright: 0.6, low: 0.45, seconds: 1.1)
    /// The passing light: its share of the swell, and whether it comes back.
    var spot = 1.0
    var returns = false

    subscript(_ s: CurveState) -> Motion {
        get {
            switch s {
            case .quiet: return Motion(bright: quiet, low: 1, seconds: 0)
            case .working: return working
            case .yourTurn: return waiting
            case .low: return limit
            }
        }
        set {
            switch s {
            case .quiet: quiet = newValue.bright
            case .working: working = newValue
            case .yourTurn: waiting = newValue
            case .low: limit = newValue
            }
        }
    }

    /// As text, to paste into a message.
    var text: String {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? e.encode(rounded)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
    /// Reads a saved look. What it doesn't know yet (a slider added since) keeps its standard value.
    static func from(_ d: Data) -> CurveLook? {
        guard let saved = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let own = try? JSONEncoder().encode(CurveLook()),
              let all = try? JSONSerialization.jsonObject(with: own) as? [String: Any],
              let both = try? JSONSerialization.data(withJSONObject: all.merging(saved) { $1 }) else { return nil }
        return try? JSONDecoder().decode(CurveLook.self, from: both)
    }
    /// A slider leaves long fractions behind.
    var rounded: CurveLook {
        func r(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        func r(_ m: Motion) -> Motion { Motion(bright: r(m.bright), low: r(m.low), seconds: r(m.seconds)) }
        var l = self
        l.length = r(length); l.depth = r(depth); l.reach = r(reach); l.soft = r(soft); l.fade = r(fade); l.flat = r(flat)
        l.line = Line(width: r(line.width), bright: r(line.bright), fade: r(line.fade))
        l.quiet = r(quiet); l.spot = r(spot)
        l.working = r(working); l.waiting = r(waiting); l.limit = r(limit)
        return l
    }
}

/// The look in use, for the notch, Settings and the window that tunes it.
final class CurveLooks: ObservableObject {
    static let shared = CurveLooks()
    private static let key = "notch.look"
    /// Off for previews: what they change must not become the user's own.
    private let keeps = !UsageFeed.isMock

    @Published var look = CurveLook() {
        didSet {
            Drop.rest = Drop.Rest(look)
            guard keeps, look != oldValue else { return }
            if look == CurveLook() { UserDefaults.standard.removeObject(forKey: Self.key) }
            else if let d = try? JSONEncoder().encode(look) { UserDefaults.standard.set(d, forKey: Self.key) }
        }
    }
    /// The state the tuning window shows; the real notch shows it too. nil = the real one.
    @Published var shown: CurveState?

    private init() {
        if keeps, let d = UserDefaults.standard.data(forKey: Self.key),
           let l = CurveLook.from(d) {
            // The standard look, but for a slider's fractions, is not a choice of its own.
            if l.rounded == CurveLook() { UserDefaults.standard.removeObject(forKey: Self.key) } else { look = l }
        }
        Drop.rest = Drop.Rest(look)        // no didSet inside init
    }
}
