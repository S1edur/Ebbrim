import SwiftUI
import AppKit

// Motion that can run all day. A SwiftUI animation that never ends redraws the
// whole full-screen panel every frame (half a CPU core); these hand a looping
// Core Animation to the window server once and cost the app nothing after that.

/// Every frame of a running layer makes the window server compose the screen
/// again, so at full rate these took a third of a core. Small, slow motion
/// looks the same at a low rate.
private let calm = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 15)
/// For what travels or blinks: at 15 a second it would step.
private let lively = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)

/// A view whose layers are set up once per `key` and then left alone.
private struct LoopLayer: NSViewRepresentable {
    let key: String
    let size: CGSize
    let build: (CALayer) -> Void

    final class Host: NSView {
        var key = ""
        var build: ((CALayer) -> Void)?
        override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        /// Core Animation drops running loops when a view leaves its window.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); rebuild() }
        func rebuild() {
            guard let layer, let build else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            let root = CALayer()
            root.frame = CGRect(origin: .zero, size: frame.size)
            root.isGeometryFlipped = true          // top-left origin, like SwiftUI
            layer.addSublayer(root)
            build(root)
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> Host {
        let v = Host(frame: NSRect(origin: .zero, size: size))
        v.key = key; v.build = build
        v.rebuild()
        return v
    }
    func updateNSView(_ v: Host, context: Context) {
        guard v.key != key else { return }
        v.key = key; v.build = build
        v.setFrameSize(size); v.rebuild()
    }
    func sizeThatFits(_ p: ProposedViewSize, nsView: Host, context: Context) -> CGSize? { size }
}

/// Three dots, the light passing through them while a chat thinks.
struct ThinkingDots: View {
    var dot: CGFloat = 3
    var gap: CGFloat = 2
    @Environment(\.accessibilityReduceMotion) private var reduce
    /// Out of sight they stand still.
    @Environment(\.cardShown) private var shown

    var body: some View {
        let d = dot, g = gap, still = reduce || !shown
        LoopLayer(key: "\(d)-\(g)-\(still)", size: CGSize(width: d * 3 + g * 2, height: d)) { root in
            let beat = 1.05
            for i in 0..<3 {
                let c = CALayer()
                c.frame = CGRect(x: CGFloat(i) * (d + g), y: 0, width: d, height: d)
                c.cornerRadius = d / 2
                c.backgroundColor = .white
                c.opacity = i == 1 ? 0.9 : 0.35
                root.addSublayer(c)
                guard !still else { continue }
                let a = CAKeyframeAnimation(keyPath: "opacity")
                a.values = [0.3, 0.95, 0.3, 0.3]
                a.keyTimes = [0, 0.25, 0.6, 1]
                a.duration = beat
                a.repeatCount = .infinity
                a.timeOffset = beat - Double(i) * beat / 3
                a.isRemovedOnCompletion = false
                a.preferredFrameRateRange = calm
                c.add(a, forKey: "think")
            }
        }
        .frame(width: d * 3 + g * 2, height: d)
        .accessibilityLabel("Working")
    }
}

/// The light in the tucked-away notch: gray, from the top of the swell, melting
/// away toward the screen edge and to both ends, inside a shape that stands
/// still. It breathes, or a brighter spot of it passes from left to right (on a
/// side edge from top to bottom).
struct Glow: View {
    let edge: Edge
    let state: CurveState
    let look: CurveLook
    let still: Bool
    let size: CGSize
    var zoom: CGFloat = 1

    var body: some View {
        let big = CGSize(width: size.width * zoom, height: size.height * zoom)
        LoopLayer(key: "\(edge.rawValue)-\(state)-\(still)-\(look)-\(zoom)", size: big) { root in
            let m = look[state], moves = !still && state != .quiet
            let mask = CAShapeLayer(), inside = CALayer()
            mask.path = Drop.atRest(edge, in: size, zoom: zoom)
            mask.contentsScale = 2
            inside.frame = root.bounds; inside.mask = mask
            root.addSublayer(inside)
            // Above the light, in place before the light's own ways out below.
            if look.line.bright > 0, look.line.width > 0 {
                let l = line(root.bounds)
                l.zPosition = 1
                inside.addSublayer(l)
            }

            guard state == .yourTurn else {
                let glow = light(m.bright, root.bounds)
                inside.addSublayer(glow)
                if moves { glow.add(breath(m, on: glow), forKey: "breathe") }
                return
            }
            // All of it dim, and the same light once more, seen through a spot that passes.
            inside.addSublayer(light(m.bright * m.low, root.bounds))
            let beam = CALayer(), spot = CAGradientLayer()
            let across = edge == .bottom, track = across ? big.width : big.height
            let wide = track * look.spot
            beam.frame = root.bounds
            beam.addSublayer(light(m.bright, root.bounds))
            spot.bounds = across ? CGRect(x: 0, y: 0, width: wide, height: big.height) : CGRect(x: 0, y: 0, width: big.width, height: wide)
            spot.position = CGPoint(x: big.width / 2, y: big.height / 2)
            spot.startPoint = CGPoint(x: across ? 0 : 0.5, y: across ? 0.5 : 0)
            spot.endPoint = CGPoint(x: across ? 1 : 0.5, y: across ? 0.5 : 1)
            // A cosine hill, so the spot has no edges of its own.
            let steps = (0...8).map { Double($0) / 8 }
            spot.colors = steps.map { CGColor(gray: 0, alpha: 0.5 - 0.5 * cos($0 * 2 * .pi)) }
            spot.locations = steps.map { $0 as NSNumber }
            beam.mask = spot
            inside.addSublayer(beam)
            guard moves else { return }
            let a = CABasicAnimation(keyPath: across ? "position.x" : "position.y")
            // Back and forth it turns at the ends; one way it leaves and comes in anew.
            // (The light is gone near the ends anyway: no need to go all the way out.)
            let out = look.returns ? 0 : wide * 0.3
            a.fromValue = -out; a.toValue = track + out
            a.duration = m.seconds
            a.autoreverses = look.returns
            a.timingFunction = CAMediaTimingFunction(name: look.returns ? .easeInEaseOut : .linear)
            spot.add(endless(a, period: m.seconds * (look.returns ? 2 : 1), rate: lively, on: spot), forKey: "pass")
        }
        .frame(width: big.width, height: big.height)
        .allowsHitTesting(false)
    }

    /// A shadow with nothing to cast it: a blurred shape for free.
    private func light(_ strength: Double, _ frame: CGRect) -> CALayer {
        let l = CALayer()
        l.frame = frame
        l.shadowPath = sky
        l.shadowColor = .white
        l.shadowOffset = .zero
        l.shadowRadius = look.soft * zoom
        l.shadowOpacity = Float(strength)
        return l
    }

    /// The line along the rim, inside the shape, melting away toward both ends.
    private func line(_ frame: CGRect) -> CALayer {
        let l = CAShapeLayer(), ends = CAGradientLayer(), across = edge == .bottom
        l.frame = frame
        l.path = Drop.rim(edge, in: size, zoom: zoom)
        l.fillColor = nil
        l.strokeColor = CGColor(gray: 1, alpha: look.line.bright)
        l.lineWidth = look.line.width * 2 * zoom       // the outer half is cut off
        l.contentsScale = 2
        ends.frame = frame
        ends.startPoint = CGPoint(x: across ? 0 : 0.5, y: across ? 0.5 : 0)
        ends.endPoint = CGPoint(x: across ? 1 : 0.5, y: across ? 0.5 : 1)
        let steps = (0...24).map { Double($0) / 24 }
        ends.locations = steps.map { $0 as NSNumber }
        ends.colors = steps.map { x -> CGColor in
            let inward = 1 - abs(x * 2 - 1)               // 0 at the ends, 1 in the middle
            let t = look.line.fade > 0 ? min(1, inward / look.line.fade) : 1
            return CGColor(gray: 0, alpha: t * t * (3 - 2 * t))
        }
        l.mask = ends
        return l
    }

    private func breath(_ m: CurveLook.Motion, on layer: CALayer) -> CAAnimation {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = m.low; a.toValue = 1
        a.duration = m.seconds / 2
        a.autoreverses = true
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return endless(a, period: m.seconds, rate: m.seconds < 2 ? lively : calm, on: layer)
    }

    /// On one clock: two of these in step stay in step, and a slider that moves
    /// something else doesn't start the breath over.
    private func endless(_ a: CABasicAnimation, period: Double, rate: CAFrameRateRange, on layer: CALayer) -> CAAnimation {
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = rate
        a.beginTime = layer.convertTime((CACurrentMediaTime() / period).rounded(.down) * period, from: nil)
        return a
    }

    /// What shines: everything beyond the top of the swell. It dips under the
    /// rim in the middle and draws away from it toward the ends.
    private var sky: CGPath {
        let half = look.length / 2, points = 48
        var p = Path()
        p.move(to: CGPoint(x: 40, y: -half))
        for i in 0...points {
            let u = Double(i) / Double(points) * 2 - 1
            // The same outline as the swell: flat in the middle, then down.
            let side = max(0, (abs(u) - Drop.Rest(look).flat) / (1 - Drop.Rest(look).flat))
            let bell = pow(cos(side * .pi / 2), 2)
            p.addLine(to: CGPoint(x: look.depth * bell - look.reach + look.fade * u * u, y: u * half))
        }
        p.addLine(to: CGPoint(x: 40, y: half))
        p.closeSubpath()
        return p.applying(Drop.transform(edge, in: CGRect(origin: .zero, size: size)))
            .applying(CGAffineTransform(scaleX: zoom, y: zoom)).cgPath
    }
}
