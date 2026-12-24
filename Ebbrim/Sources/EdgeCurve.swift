import SwiftUI

/// What the tucked-away notch has to say.
enum CurveState: CaseIterable {
    case quiet          // nothing going on
    case working        // a chat is at work
    case yourTurn       // a chat waits for you
    case low            // a limit is nearly out

    var label: String {
        switch self {
        case .quiet: return "Ebbrim, tucked away"
        case .working: return "Ebbrim: chats are working"
        case .yourTurn: return "Ebbrim: a chat waits for you"
        case .low: return "Ebbrim: a limit is nearly out"
        }
    }

    /// The one thing worth saying: a limit nearly out, then your turn, then work
    /// in progress. A limit merely at risk keeps for the notch itself: a siren
    /// all day would say nothing.
    static func of(levels: [UsageLevel], chats: ChatSummary) -> CurveState {
        if levels.contains(.critical) { return .low }
        if chats.asks > 0 { return .yourTurn }
        return chats.working > 0 ? .working : .quiet
    }
}

/// The notch tucked away: a low swell of black liquid on the screen edge, no
/// icons, only a soft gray light at the top of it. It breathes slowly while
/// chats work, passes from left to right when one waits for you, and blinks
/// fast and bright when a limit is nearly out. The shape never moves.
struct EdgeCurve: View {
    let edge: Edge
    let state: CurveState
    /// Draw the liquid too. Off over the notch, which draws its own.
    var filled = true
    /// Drawn this many times larger (the tuning window).
    var zoom: CGFloat = 1
    @ObservedObject private var looks = CurveLooks.shared
    @Environment(\.accessibilityReduceMotion) private var reduce

    /// Room for the swell; the light never leaves it.
    static let box: CGFloat = 24

    private var size: CGSize {
        let l = looks.look.length
        return edge == .bottom ? CGSize(width: l, height: Self.box) : CGSize(width: Self.box, height: l)
    }

    var body: some View {
        let big = CGSize(width: size.width * zoom, height: size.height * zoom)
        ZStack {
            if filled { Path(Drop.atRest(edge, in: size, zoom: zoom)).fill(.black) }
            Glow(edge: edge, state: state, look: looks.look, still: reduce, size: size, zoom: zoom)
        }
        .frame(width: big.width, height: big.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.label)
    }
}
