import SwiftUI
import AppKit

/// The site's "lit" material (the open Discover pill at rest): warm orange
/// with a light top edge. Marks the one thing that waits for you.
enum Lit {
    static let fill = LinearGradient(colors: [Color(red: 0.91, green: 0.314, blue: 0.102),
                                              Color(red: 1, green: 0.416, blue: 0.165)],
                                     startPoint: .leading, endPoint: .trailing)
    static let sheen = LinearGradient(stops: [.init(color: .white.opacity(0.16), location: 0),
                                              .init(color: .clear, location: 0.45)],
                                      startPoint: .top, endPoint: .bottom)
    /// A rounded shape in the lit material.
    static func background(_ r: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: r, style: .continuous).fill(fill)
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).fill(sheen))
    }
}

/// How the pill and the card count chats.
struct ChatSummary: Equatable {
    /// Waiting for an answer, and simply finished.
    var asks = 0, done = 0
    var working = 0
    init(_ chats: [ChatItem] = []) {
        asks = chats.filter { $0.state == .asks }.count
        done = chats.filter { $0.state == .done }.count
        working = chats.filter { $0.state == .working }.count
    }
}

/// "now" / "5m" / "2h" / "1d", since a moment.
func chatAgo(_ d: Date, now: Date = Date()) -> String {
    let s = max(0, now.timeIntervalSince(d))
    if s < 60 { return "now" }
    if s < 3600 { return "\(Int(s / 60))m" }
    if s < 86400 { return "\(Int(s / 3600))h" }
    return "\(Int(s / 86400))d"
}

/// Hover card for chats (Figma "Chats"): what waits for you on top, each with
/// its question or summary; then the chats at work and the last plain ones, one
/// bare line each. The ones that are simply open are only counted. Clicking a chat brings its app
/// forward.
struct ChatsTooltipView: View {
    let chats: [ChatItem]
    let onOpen: (ChatItem) -> Void

    static let listMaxH: CGFloat = 340

    private var turn: [ChatItem] { chats.filter { $0.state.isYourTurn } }
    private var working: [ChatItem] { chats.filter { $0.state == .working } }
    private var recent: [ChatItem] { chats.filter { $0.state == .recent } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if chats.isEmpty {
                StateNote(icon: "ellipsis.bubble", tint: .white.opacity(0.6),
                          title: "No chats open",
                          detail: "Claude, Codex and ChatGPT chats show up here while they work, and when one needs you.")
                    .padding(.top, 2)
            } else if turn.isEmpty && working.isEmpty {
                StateNote(icon: "checkmark", tint: .white.opacity(0.6),
                          title: "All quiet",
                          detail: "No chat is working, and none waits for you.")
                    .padding(.top, 2).padding(.bottom, recent.isEmpty ? 0 : 6)
            }
            if !(turn + working + recent).isEmpty {
                CardScroll(panel: .chats, maxH: Self.listMaxH) {
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        // Lazy: with dozens of chats only the rows in view are made.
                        LazyVStack(alignment: .leading, spacing: 0) {
                            section("Your turn", turn, gap: 6) { TurnRow(chat: $0, now: ctx.date, onOpen: onOpen) }
                            section("Working", working, gap: 0) { LineRow(chat: $0, now: ctx.date, onOpen: onOpen) }
                            section("Recent", recent, gap: 0) { LineRow(chat: $0, now: ctx.date, onOpen: onOpen) }
                        }
                    }
                }
            }
        }
        .padding(CardMetrics.pad)
        .frame(width: CardMetrics.width, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "ellipsis.bubble").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Text("Chats").font(CardType.title).tracking(-0.15).foregroundStyle(.white)
            }
            Spacer(minLength: 8)
            let n = chats.count - recent.count          // recent ones aren't open
            if !working.isEmpty {
                Text("\(working.count) working")
                    .font(.custom("Inter", size: 13).monospacedDigit()).tracking(-0.2)
                    .foregroundStyle(.white.opacity(0.5))
                    .contentTransition(.numericText(value: Double(working.count)))
            }
            Text(n == 0 ? "None open" : "\(n) open")
                .font(.custom("Inter", size: 13).weight(.medium).monospacedDigit())
                .tracking(-0.2)
                .foregroundStyle(n == 0 ? .white.opacity(0.45) : .white)
                .contentTransition(.numericText(value: Double(n)))
        }
    }

    @ViewBuilder private func section<Row: View>(_ title: String, _ items: [ChatItem], gap: CGFloat,
                                                 @ViewBuilder row: @escaping (ChatItem) -> Row) -> some View {
        if !items.isEmpty {
            Text(title).font(CardType.caption).foregroundStyle(.white.opacity(0.4))
                .padding(.horizontal, 2).padding(.bottom, 6)
            ForEach(items) { row($0).padding(.bottom, $0.id == items.last?.id ? 0 : gap) }
            Color.clear.frame(height: items.last?.id == (turn + working + recent).last?.id ? 4 : 10)
        }
    }
}

/// A chat's logo and title, with the terminal app it runs in.
private struct ChatTitle: View {
    let chat: ChatItem
    var strong = false
    var light: Double = 1
    var body: some View {
        HStack(spacing: 6) {
            ProviderLogo(kind: chat.kind, size: 12, color: .white.opacity(0.75 * light))
            Text(chat.title).font(.custom("Inter", size: 11).weight(strong ? .medium : .regular))
                .foregroundStyle(.white.opacity(light))
                .lineLimit(1).truncationMode(.tail)
            if let app = chat.app {
                Text(app).font(CardType.caption).foregroundStyle(.white.opacity(0.35)).fixedSize()
                    .accessibilityLabel("In \(app)")
            } else if chat.terminal != nil {
                Image(systemName: "terminal").font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
                    .accessibilityLabel("In a terminal")
            }
        }
    }
}

/// How a chat of yours stands, as one small mark: orange when it asks you
/// something, a quiet check when it is finished.
struct TurnMark: View {
    let state: ChatItem.State
    var size: CGFloat = 13
    var body: some View {
        let asks = state == .asks
        Image(systemName: asks ? "questionmark.bubble.fill" : "checkmark")
            .font(.system(size: asks ? size : size * 0.8, weight: asks ? .medium : .semibold))
            .foregroundStyle(asks ? Theme.claudeOrange : .white.opacity(0.6))
            .frame(width: size + 3, height: size + 1)
            .accessibilityLabel(asks ? "Asks you" : "Finished")
    }
}

/// A chat that waits for you: logo and title on one line with its mark and
/// time, the question or the summary under it.
private struct TurnRow: View {
    let chat: ChatItem
    let now: Date
    let onOpen: (ChatItem) -> Void
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                ChatTitle(chat: chat, strong: true)
                Spacer(minLength: 4)
                TurnMark(state: chat.state)
                Text(chatAgo(chat.since, now: now)).font(CardType.caption).foregroundStyle(.white.opacity(0.4))
                    .fixedSize()
            }
            Text(chat.detail).font(CardType.caption)
                .foregroundStyle(.white.opacity(chat.state == .asks ? 0.85 : 0.5))
                .lineLimit(2).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 7).padding(.horizontal, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(hovered ? 0.09 : 0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { onOpen(chat) }
        .animation(.smooth(duration: 0.14), value: hovered)
        .help(chat.place)
    }
}

/// One bare line. A chat at work has its dots running and the agents it sent
/// off; a recent one is quieter.
private struct LineRow: View {
    let chat: ChatItem
    let now: Date
    let onOpen: (ChatItem) -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 6) {
            ChatTitle(chat: chat, light: hovered ? 1 : chat.state == .working ? 0.8 : 0.6)
            Spacer(minLength: 4)
            if !chat.agents.isEmpty {
                HStack(spacing: 2) {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: 8, weight: .medium))
                    Text(verbatim: "\(chat.agents.count)").font(CardType.caption.monospacedDigit())
                }
                .foregroundStyle(.white.opacity(0.5)).fixedSize()
                .help("Agents: " + chat.agents.map(\.task).joined(separator: ", "))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(chat.agents.count) agents")
            }
            if chat.state == .working { ThinkingDots() }
            Text(chatAgo(chat.since, now: now)).font(CardType.caption).foregroundStyle(.white.opacity(0.4))
                .fixedSize()
        }
        .padding(.vertical, 5).padding(.horizontal, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(hovered ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { onOpen(chat) }
        .animation(.smooth(duration: 0.14), value: hovered)
        .help(chat.place)
    }
}

/// The Chats chip of the pill: how many chats wait for you (lit), or how many
/// are working (the bubble's dots run), or nothing.
struct ChatsChipFace: View {
    let summary: ChatSummary
    var horizontal = false

    /// Orange only when a chat waits for an answer. Then the ones at work,
    /// then the finished ones, both plain.
    private var lit: Bool { summary.asks > 0 }
    private var thinking: Bool { !lit && summary.working > 0 }
    private var count: Int { lit ? summary.asks : thinking ? summary.working : summary.done }
    private var dim: Bool { count == 0 }

    var body: some View {
        let number = Text(verbatim: "\(count)")
            .font(Theme.notchFont.monospacedDigit())
            .foregroundStyle(.white.opacity(lit ? 1 : dim ? 0.45 : 0.75))
            .fixedSize()
        let icon = Image(systemName: thinking ? "bubble" : !lit && summary.done > 0 ? "checkmark.bubble" : "ellipsis.bubble")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(lit ? 1 : dim ? 0.6 : 0.85))
            .overlay { if thinking { ThinkingDots(dot: 2, gap: 1).offset(y: -1) } }
            .frame(width: 16, height: 16)
        Group {
            if horizontal {
                HStack(spacing: 3) { number; icon }
                    .frame(width: NotchLayout.rowChipW, height: NotchLayout.rowItemH)
            } else {
                VStack(spacing: 2) { number.frame(height: 12); icon }
                    .padding(4)
            }
        }
        .background {
            let r: CGFloat = horizontal ? 7 : 9
            if lit { Lit.background(r) } else {
                RoundedRectangle(cornerRadius: r, style: .continuous).fill(.white.opacity(dim ? 0.05 : 0.08))
            }
        }
        .frame(height: horizontal ? NotchLayout.rowItemH : NotchLayout.chipH)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chats: \(summary.asks) waiting for you, \(summary.working) working, \(summary.done) finished")
    }
}

/// What the chip grows into when a chat's turn ends (the chat island): the
/// chat's mark (asks you / finished), logo and title on one line. Wider than
/// the column on purpose.
struct ChatIslandInfo: View {
    let chat: ChatItem
    let onWidth: (CGFloat) -> Void

    var body: some View {
        HStack(spacing: 7) {
            TurnMark(state: chat.state, size: 14)
            ProviderLogo(kind: chat.kind, color: .white.opacity(0.75))
            Text(chat.title).font(Theme.notchFont).foregroundStyle(.white.opacity(0.8))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: 170, alignment: .leading)
        }
        .padding(.horizontal, 2)
        .frame(minWidth: 126, alignment: .leading)
        .fixedSize()
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { onWidth($0) }
    }
}
