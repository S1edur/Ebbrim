import SwiftUI

/// The outline of the notch on its way between the tucked-away curve and the
/// full pill, as one drop of black liquid: first it swells out of the edge,
/// round and narrow, then it spreads along the edge and squares up.
///
/// In left-edge coordinates: x = away from the edge, y = along it, the middle
/// of the notch at y = 0. `p`: 0 = the curve, 1 = the pill (a spring may pass 1).
enum Drop {
    /// The curve at rest: how long it lies along the edge, how far it reaches in.
    struct Rest: Equatable {
        var length: CGFloat, depth: CGFloat
        /// The share of its length that is flat on top: 0 = a round top.
        var flat: CGFloat
        init(_ l: CurveLook) { length = l.length; depth = l.depth; flat = min(0.9, max(0, l.flat)) }
    }
    /// Mirrored from CurveLooks, so the drawing and the hover zone agree.
    nonisolated(unsafe) static var rest = Rest(CurveLook())

    private static func ease(_ x: CGFloat) -> CGFloat { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
    private static func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

    /// How far it reaches in: most of the way before the drop spreads.
    static func depth(_ p: CGFloat, thickness t: CGFloat) -> CGFloat {
        guard p < 1 else { return t * (1 + (p - 1) * 0.6) }
        let out = 1 - pow(1 - min(1, max(0, p) / 0.8), 2)
        return mix(rest.depth, t, out)
    }
    /// How long it lies along the edge, the flares included.
    static func length(_ p: CGFloat, full: CGFloat) -> CGFloat {
        guard p < 1 else { return full * (1 + (p - 1) * 0.2) }
        return mix(rest.length, full, ease((p - 0.24) / 0.76))
    }

    /// `corner`: the pill's inner corner; `flare`: where it meets the edge.
    static func path(_ p: CGFloat, thickness: CGFloat, length pill: CGFloat, corner: CGFloat, flare: CGFloat = 10) -> Path {
        let half = length(p, full: pill + flare * 2) / 2
        let d = max(0, depth(p, thickness: thickness))
        let m = ease(p / 0.92)
        // The side leaves the edge at a slope that stands up as the pill forms.
        // At rest the numbers below draw a plain cosine wave.
        // A flat top leaves less length for the two sides.
        let round = 1 - rest.flat
        let slope = mix(atan(.pi * rest.depth / (rest.length * round)), .pi / 2, m), s = sin(slope), c = cos(slope)
        let wall = m * m * max(0, d - corner - flare)
        let rise = max(0, d - wall * s)
        let share = mix(0.5, flare / (flare + corner), m)
        let fv = rise * share, cv = rise - fv
        var fu = mix(half * 0.5 * round, flare, m), cu = mix(half * 0.5 * round, corner, m)
        let room = max(0, half - wall * c)
        if fu + cu > room, fu + cu > 0 { let k = room / (fu + cu); fu *= k; cu *= k }

        // One side, from the edge to the middle; the other one mirrors it.
        let a = CGPoint(x: 0, y: -half)
        let b = CGPoint(x: fv, y: -half + fu)
        let e = CGPoint(x: fv + wall * s, y: b.y + wall * c)
        let f = CGPoint(x: d, y: e.y + cu)
        let hf = mix(fu * 0.326, fv * 0.62, m), hc = mix(cu * 0.326, cv * 0.62, m)
        let a1 = CGPoint(x: 0, y: a.y + fu * mix(0.362, 0.66, m)), b1 = CGPoint(x: b.x - hf * s, y: b.y - hf * c)
        let e1 = CGPoint(x: e.x + hc * s, y: e.y + hc * c), f1 = CGPoint(x: d, y: f.y - cu * mix(0.362, 0.62, m))
        func up(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x, y: -q.y) }

        var path = Path()
        path.move(to: a)
        path.addCurve(to: b, control1: a1, control2: b1)
        path.addLine(to: e)
        path.addCurve(to: f, control1: e1, control2: f1)
        path.addLine(to: up(f))
        path.addCurve(to: up(e), control1: up(f1), control2: up(e1))
        path.addLine(to: up(b))
        path.addCurve(to: up(a), control1: up(b1), control2: up(a1))
        path.closeSubpath()
        return path
    }

    /// The curve at rest, in a view of `size` on `edge`.
    static func atRest(_ edge: Edge, in size: CGSize, zoom: CGFloat = 1) -> CGPath {
        path(0, thickness: 0, length: 0, corner: 0).applying(transform(edge, in: CGRect(origin: .zero, size: size)))
            .applying(CGAffineTransform(scaleX: zoom, y: zoom)).cgPath
    }

    /// Its outline without the side that lies on the screen edge.
    static func rim(_ edge: Edge, in size: CGSize, zoom: CGFloat = 1) -> CGPath {
        var open = Path()
        Path(atRest(edge, in: size, zoom: zoom)).forEach { e in
            switch e {
            case .move(let p): open.move(to: p)
            case .line(let p): open.addLine(to: p)
            case .quadCurve(let p, let c): open.addQuadCurve(to: p, control: c)
            case .curve(let p, let a, let b): open.addCurve(to: p, control1: a, control2: b)
            case .closeSubpath: break
            }
        }
        return open.cgPath
    }

    /// From left-edge coordinates (middle at 0) into a view on `edge`.
    static func transform(_ edge: Edge, in r: CGRect) -> CGAffineTransform {
        switch edge {
        case .left: return CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: r.minX, ty: r.midY)
        case .right: return CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: r.maxX, ty: r.midY)
        case .bottom: return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: r.midX, ty: r.maxY)
        }
    }
}

/// The pill's black: the notch itself once it is out, the drop on the way.
/// In the left-edge frame, like NotchShape.
struct PillShape: Shape {
    var notch: NotchShape
    var drop: CGFloat
    /// Only so that a new curve counts as a change and is drawn.
    var rest = Drop.rest

    var animatableData: AnimatablePair<NotchShape.AnimatableData, CGFloat> {
        get { AnimatablePair(notch.animatableData, drop) }
        set { notch.animatableData = newValue.first; drop = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        // Lifted off the edge it is a capsule. The last trace of that motion
        // lives on well after it docked and must not hold the drop back.
        if abs(drop - 1) < 0.002 || notch.detach > 0.1 { return notch.path(in: r) }
        return Drop.path(drop, thickness: r.width, length: r.height, corner: notch.radius)
            .applying(Drop.transform(.left, in: r))
    }
}

/// What the pill holds, coming up inside the drop: nothing shows until the
/// drop has room for it, and nothing ever leaves its outline.
struct InDrop: ViewModifier, Animatable {
    var drop: CGFloat
    let edge: Edge
    let corner: CGFloat
    var animatableData: CGFloat { get { drop } set { drop = newValue } }

    func body(content: Content) -> some View {
        let seen = min(1, max(0, (drop - 0.55) / 0.4))
        content
            .opacity(seen)
            .blur(radius: (1 - seen) * 3)
            .mask { Outline(drop: drop, edge: edge, corner: corner).fill(reveal(seen)) }
    }

    /// Comes up from the middle out, the way the drop spreads.
    private func reveal(_ seen: CGFloat) -> LinearGradient {
        let soft: CGFloat = 0.25, s = seen * (0.5 + soft) - soft
        func at(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
        let across = edge == .bottom
        return LinearGradient(stops: [.init(color: .black.opacity(seen >= 1 ? 1 : 0), location: at(0.5 - s - soft)),
                                      .init(color: .black, location: at(0.5 - max(0, s))),
                                      .init(color: .black, location: at(0.5 + max(0, s))),
                                      .init(color: .black.opacity(seen >= 1 ? 1 : 0), location: at(0.5 + s + soft))],
                              startPoint: across ? .leading : .top, endPoint: across ? .trailing : .bottom)
    }

    private struct Outline: Shape {
        var drop: CGFloat
        let edge: Edge
        let corner: CGFloat
        var animatableData: CGFloat { get { drop } set { drop = newValue } }
        func path(in r: CGRect) -> Path {
            // Out: the island may reach well past the pill, so nothing is cut.
            guard drop < 0.99 else { return Path(r.insetBy(dx: -400, dy: -400)) }
            let across = edge == .bottom
            return Drop.path(drop, thickness: across ? r.height : r.width, length: across ? r.width : r.height, corner: corner)
                .applying(Drop.transform(edge, in: r))
        }
    }
}
