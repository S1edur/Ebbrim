import SwiftUI
import AppKit

/// The bench for the tucked-away notch: every number behind its shape and its
/// light on a slider, the result drawn large, and the real notch on the screen
/// edge showing the same thing while this window is open.
struct TuneView: View {
    @ObservedObject var model: NotchModel
    var copy: (String) -> Void = { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }
    var scrolls = true
    @ObservedObject private var looks = CurveLooks.shared
    @State private var bright = false
    @State private var copied = false
    /// What Reset threw away, to bring back.
    @State private var before: CurveLook?

    static let size = CGSize(width: 820, height: 740)

    private var state: CurveState { looks.shown ?? .working }
    private var look: Binding<CurveLook> { $looks.look }
    private var across: Bool { model.edge == .bottom }

    var body: some View {
        HStack(spacing: 0) {
            stage.frame(width: 390)
            Rectangle().fill(SetupStyle.hairline).frame(width: 0.5)
            VStack(spacing: 0) {
                let page = sliders.padding(.horizontal, 22).padding(.top, 40).padding(.bottom, 22)
                if scrolls { ScrollView { page }.scrollIndicators(.never) } else { page }
                Rectangle().fill(SetupStyle.hairline).frame(height: 0.5)
                footer.padding(.horizontal, 22).padding(.vertical, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(SetupStyle.bg)
        .preferredColorScheme(.dark)
        .onChange(of: looks.look) { _, new in
            copied = false
            if new != CurveLook() { before = nil }
        }
    }

    // MARK: the stage

    private var stage: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Shape and light").font(.custom("Inter", size: 17).weight(.semibold)).tracking(-0.2)
                    .foregroundStyle(.white)
                Spacer()
                Segments(options: [false, true], label: { $0 ? "Light" : "Dark" }, selection: bright) { bright = $0 }
            }
            .padding(.top, 36)
            screen(state, zoom: min(4.5, 250 / looks.look.length * (across ? 1.3 : 1)))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            // Every state in its real size, to compare; a click chooses one.
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { tile(.quiet); tile(.working) }
                GridRow { tile(.yourTurn); tile(.low) }
            }
            Text(model.autoHide ? "The notch on your screen shows the chosen one."
                                : "The notch is set to Always visible, so only this window shows it.")
                .font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 22).padding(.bottom, 20)
    }

    /// A piece of screen with the curve on its edge.
    private func screen(_ s: CurveState, zoom: CGFloat) -> some View {
        ZStack(alignment: across ? .bottom : model.edge == .left ? .leading : .trailing) {
            LinearGradient(colors: bright ? [Color(white: 0.95), Color(white: 0.82)] : [Color(white: 0.3), Color(white: 0.2)],
                           startPoint: .top, endPoint: .bottom)
            EdgeCurve(edge: model.edge, state: s, zoom: zoom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tile(_ s: CurveState) -> some View {
        let on = s == state
        return Button { looks.shown = s } label: {
            VStack(spacing: 6) {
                screen(s, zoom: across ? 1 : min(1, 60 / looks.look.length)).frame(height: across ? 44 : 64)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(Self.name(s)).font(SetupStyle.rowBody.weight(.medium)).foregroundStyle(.white.opacity(on ? 1 : 0.6))
            }
            .padding(6)
            .background(.white.opacity(on ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(on ? 0.6 : 0), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Self.name(s))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    static func name(_ s: CurveState) -> String {
        switch s {
        case .quiet: return "Quiet"
        case .working: return "Working"
        case .yourTurn: return "Waiting"
        case .low: return "Limit"
        }
    }

    // MARK: the numbers

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup(title: motionTitle) {
                VStack(spacing: 0) {
                    if state == .quiet {
                        row("Brightness", look.quiet, 0...1, percent)
                    } else {
                        row("Brightness", look[state].bright, 0.05...1, percent)
                        row(state == .yourTurn ? "Light around it" : "Dims down to", look[state].low, 0...1, percent)
                        switch state {
                        case .yourTurn:
                            row("One pass", look[state].seconds, 0.8...8, seconds)
                            row("Width of the light", look.spot, 0.15...2.5, percent)
                            HStack {
                                Text("Direction").font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.75))
                                Spacer()
                                Segments(options: [false, true], label: { $0 ? "There and back" : "One way" },
                                         selection: looks.look.returns) { looks.look.returns = $0 }
                            }
                            .padding(.vertical, 6)
                        case .low: row("One blink", look[state].seconds, 0.5...4, seconds)
                        default: row("One blink", look[state].seconds, 1...12, seconds)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            SettingsGroup(title: "Shape") {
                VStack(spacing: 0) {
                    row("Height", across ? look.depth : look.length, across ? 2...20 : 40...140, points)
                    row("Flat top", look.flat, 0...0.9, percent)
                    row("Width", across ? look.length : look.depth, across ? 40...140 : 2...20, points)
                }
                .padding(.vertical, 8)
            }
            SettingsGroup(title: "Outline, in every state") {
                VStack(spacing: 0) {
                    row("Line brightness", look.line.bright, 0...1, percent)
                    row("Line width", look.line.width, 0.25...4, points)
                    row("Line fade", look.line.fade, 0...1, percent)
                }
                .padding(.vertical, 8)
            }
            SettingsGroup(title: "Light, in every state") {
                VStack(spacing: 0) {
                    row("Reaches down", look.reach, 0...8, points)
                    row("Softness", look.soft, 0.2...12, points)
                    row("Fades to the ends", look.fade, 0...24, points)
                }
                .padding(.vertical, 8)
            }
        }
    }

    private var motionTitle: String {
        switch state {
        case .quiet: return "Nothing going on"
        case .working: return "Chats working"
        case .yourTurn: return "A chat waits for you"
        case .low: return "A limit is nearly out"
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func seconds(_ v: Double) -> String { String(format: "%.1f s", v) }
    private func points(_ v: Double) -> String { String(format: "%.1f pt", v) }

    private func row(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ text: (Double) -> String) -> some View {
        HStack(spacing: 12) {
            Text(title).font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.75))
                .frame(width: 112, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small).tint(.white.opacity(0.7))
                .accessibilityLabel(title).accessibilityValue(text(value.wrappedValue))
            Text(text(value.wrappedValue)).font(SetupStyle.rowBody.monospacedDigit()).foregroundStyle(.white.opacity(0.9))
                .frame(width: 50, alignment: .trailing)
        }
        .padding(.vertical, 6)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let old = before {
                PillButton(title: "Undo reset") { looks.look = old; before = nil }
            } else {
                PillButton(title: "Reset") { let old = looks.look; looks.look = CurveLook(); before = old }
                    .disabled(looks.look == CurveLook()).opacity(looks.look == CurveLook() ? 0.4 : 1)
            }
            Spacer()
            PillButton(title: copied ? "Copied" : "Copy values", prominent: true) { copy(looks.look.text); copied = true }
        }
    }
}
