import SwiftUI
import AppKit

/// The list of a hover card: as tall as its rows up to `maxH`, then it
/// scrolls, fading on whichever edge has more rows behind it.
struct CardScroll<Content: View>: View {
    let panel: ActivePanel
    let maxH: CGFloat
    @ViewBuilder let content: Content
    /// Off the screen the list is only its own size: its rows, with their dots
    /// and hover areas, made every frame of the notch's motion cost twice as much.
    @Environment(\.cardLive) private var live
    @State private var h: CGFloat = 0
    @State private var moreAbove = false
    @State private var moreBelow = true
    private let fade: CGFloat = 22

    private var rows: some View {
        content.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { h = $0 }
    }

    var body: some View {
        if !live, h > 0 {
            Color.clear.frame(height: min(h, maxH))
        } else if h <= maxH {
            rows
        } else {
            ScrollView(.vertical) { rows.background(ScrollMark(panel: panel)) }
                .scrollIndicators(.never)
                .frame(height: maxH)
                .onScrollGeometryChange(for: [Bool].self) { g in
                    let y = g.contentOffset.y + g.contentInsets.top
                    // The card's opening animation leaves the list a point or two off its top.
                    let slack: CGFloat = 4
                    return [y > slack, y + g.containerSize.height < g.contentSize.height - slack]
                } action: { _, edges in
                    moreAbove = edges[0]; moreBelow = edges[1]
                }
                .mask {
                    LinearGradient(stops: [.init(color: moreAbove ? .clear : .black, location: 0),
                                           .init(color: .black, location: fade / maxH),
                                           .init(color: .black, location: 1 - fade / maxH),
                                           .init(color: moreBelow ? .clear : .black, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .animation(.smooth(duration: 0.18), value: moreAbove)
                        .animation(.smooth(duration: 0.18), value: moreBelow)
                }
        }
    }
}

private struct CardLiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// The card is on the screen, or on its way in or out.
    var cardLive: Bool {
        get { self[CardLiveKey.self] }
        set { self[CardLiveKey.self] = newValue }
    }
}

/// Finds the scroll view of a card's list. The panel takes every event itself
/// (so it can stay click-through), then hands the wheel to the open card's list.
enum CardScrollers {
    private final class Ref { weak var view: NSView?; init(_ v: NSView) { view = v } }
    nonisolated(unsafe) private static var marks: [ActivePanel: Ref] = [:]
    static func register(_ v: NSView, _ p: ActivePanel) { marks[p] = Ref(v) }
    static func list(_ p: ActivePanel) -> NSScrollView? { marks[p]?.view?.enclosingScrollView }
}

private struct ScrollMark: NSViewRepresentable {
    let panel: ActivePanel
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        CardScrollers.register(v, panel)
        return v
    }
    func updateNSView(_ v: NSView, context: Context) { CardScrollers.register(v, panel) }
}
