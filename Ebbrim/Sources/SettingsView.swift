import SwiftUI

/// Settings, opened from the gear at the end of the hovered pill (or the
/// menu). Laid out the way macOS (and Dia) lay settings out: sections in a
/// sidebar on the left, the open section on the right, in Ebbrim's own
/// SetupStyle (white accent, rows on white 4.5%). Switches only ask the data
/// layer; what they show is its real answer.
struct SettingsView: View {
    @ObservedObject var feed: UsageFeed
    @ObservedObject var model: NotchModel
    @ObservedObject var chats: ChatStore
    @ObservedObject var alerts: ActivityTracker
    let onEdge: (Edge) -> Void
    let onRefresh: () -> Void
    var onWelcome: () -> Void = {}
    var onAccess: () -> Void = {}
    var onQuit: () -> Void = {}
    var onTune: () -> Void = {}

    /// One place for each thing: Accounts and Chats say what Ebbrim reads,
    /// Notifications when it speaks up, Appearance everything about how the
    /// notch looks (what is in it, in which order, where, and when).
    enum Pane: String, CaseIterable, Identifiable {
        case accounts, chats, notifications, appearance, general
        var id: Self { self }
        var title: String {
            switch self {
            case .accounts: return "Accounts"
            case .chats: return "Chats"
            case .notifications: return "Notifications"
            case .appearance: return "Appearance"
            case .general: return "General"
            }
        }
    }

    /// The section open first (Settings opens on Accounts).
    var startPane: Pane = .accounts
    var scrolls = true
    @State private var chosen: Pane?
    private var pane: Pane { chosen ?? startPane }

    /// Window size; main.swift opens the window at this size.
    static let size = CGSize(width: 780, height: 560)

    var body: some View {
        HStack(spacing: 0) {
            sidebar.accessibilityElement(children: .contain).accessibilityLabel("Sections")
            Rectangle().fill(SetupStyle.hairline).frame(width: 0.5)
            VStack(alignment: .leading, spacing: 0) {
                // In line with the traffic lights, which sit over the sidebar.
                Text(pane.title)
                    .font(.custom("Inter", size: 17).weight(.semibold)).tracking(-0.2)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .frame(height: 52)
                Rectangle().fill(SetupStyle.hairline).frame(height: 0.5)
                let page = content
                    .padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if scrolls {
                    // No indicator: with "always show scroll bars" it took width from the page.
                    ScrollView { page }.scrollIndicators(.never).id(pane)
                } else {
                    page        // snapshots: an offscreen render draws nothing inside a ScrollView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(SetupStyle.bg)
        .preferredColorScheme(.dark)
    }

    // MARK: sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            EbbrimLogo(height: 18)
                .padding(.leading, 12).padding(.top, 52).padding(.bottom, 18)
            ForEach(Pane.allCases) { p in
                SidebarItem(pane: p, on: pane == p) { chosen = p }
            }
            Spacer(minLength: 12)
            Text("Ebbrim \(Self.version)")
                .font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.4))
                .padding(.leading, 12).padding(.bottom, 16)
        }
        .padding(.horizontal, 10)
        .frame(width: 210, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(white: 0.075))
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    // MARK: panes

    @ViewBuilder private var content: some View {
        switch pane {
        case .accounts: AccountsPane(feed: feed, model: model, onRefresh: onRefresh)
        case .chats: ChatsPane(chats: chats)
        case .notifications: NotificationsPane(chats: chats, alerts: alerts)
        case .appearance:
            VStack(alignment: .leading, spacing: 24) {
                NotchContent(feed: feed, model: model, chats: chats)
                SettingsGroup(title: "When the notch shows",
                              note: model.autoHide
                                ? "Move the cursor to the light and the notch comes out. It also comes out for the alerts you turned on in Notifications."
                                : nil) {
                    PresencePicker(edge: model.edge, autoHide: model.autoHide) { model.autoHide = $0 }
                        .padding(.vertical, 14)
                    if model.autoHide {
                        Hairline()
                        CurveLegend()
                        Hairline()
                        PlainRow(title: "Shape and light", detail: "Set the size, the light and how it moves, and see it live.") {
                            PillButton(title: "Fine-tune…", action: onTune)
                        }
                    }
                }
                SettingsGroup(title: "Where it sits",
                              note: "You can also drag the notch to any of these edges.") {
                    EdgePicker(edge: model.edge, onEdge: onEdge).padding(.vertical, 14)
                }
            }
        case .general:
            VStack(alignment: .leading, spacing: 24) {
                SettingsGroup {
                    LoginRow(feed: feed)
                    Hairline()
                    PlainRow(icon: "hand.raised", title: "What Ebbrim reads", detail: "Every source, when it was last read, and what is never touched.") {
                        PillButton(title: "Show", action: onAccess)
                    }
                    Hairline()
                    PlainRow(icon: "sparkles", title: "Welcome tour", detail: "The first-run tour, from the start.") {
                        PillButton(title: "Open", action: onWelcome)
                    }
                    Hairline()
                    PlainRow(icon: "xmark", title: "Quit Ebbrim", detail: "The notch goes away until you open Ebbrim again.") {
                        PillButton(title: "Quit", action: onQuit)
                    }
                }
                SettingsGroup { UninstallRow(feed: feed) }
            }
        }
    }
}

/// One section in the sidebar: white when open, the way Ebbrim marks a choice.
private struct SidebarItem: View {
    let pane: SettingsView.Pane
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon.frame(width: 16, height: 16)
                Text(pane.title).font(.custom("Inter", size: 13.5).weight(.medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(on ? Color(white: 0.055) : .white.opacity(0.82))
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(on ? Color.white : Color.white.opacity(hover ? 0.05 : 0),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var icon: some View {
        switch pane {
        case .accounts: Image(systemName: "person.2").font(.system(size: 12.5, weight: .medium))
        case .chats: Image(systemName: "ellipsis.bubble").font(.system(size: 13, weight: .medium))
        case .notifications: Image(systemName: "bell").font(.system(size: 13, weight: .medium))
        case .appearance: Image(systemName: "rectangle.righthalf.inset.filled").font(.system(size: 13, weight: .medium))
        case .general: Image(systemName: "gearshape").font(.system(size: 13, weight: .medium))
        }
    }
}

/// A titled group of rows on the row surface, with an optional note under it.
struct SettingsGroup<Content: View>: View {
    var title: String? = nil
    var note: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.custom("Inter", size: 13.5).weight(.semibold))
                    .foregroundStyle(.white).padding(.leading, 2)
            }
            VStack(spacing: 0) { content }
                .padding(.horizontal, 16)
                .background(SetupStyle.row, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
            if let note {
                Text(note).font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 2)
            }
        }
    }
}

/// A row with a title, a line under it, and one control on the right.
struct PlainRow<Trailing: View>: View {
    var icon: String? = nil
    let title: String
    let detail: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            if let icon { RowIcon(symbol: icon) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(SetupStyle.rowTitle).foregroundStyle(.white)
                Text(detail).font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, 14)
    }
}

// MARK: Accounts

/// Connected sources (pencil to rename, Disconnect), then the ones not
/// connected with their Connect button. How they look in the notch is
/// Appearance's business.
private struct AccountsPane: View {
    @ObservedObject var feed: UsageFeed
    @ObservedObject var model: NotchModel
    let onRefresh: () -> Void

    private func enabled(_ k: ProviderKind) -> Bool {
        k == .claude ? feed.settings.claudeEnabled : feed.settings.codexEnabled
    }

    var body: some View {
        let connected = model.order.filter(enabled)
        let off = model.order.filter { !enabled($0) }
        let terminal = SourceRow.showsTerminal(feed: feed)
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup(title: "Connected") {
                if connected.isEmpty {
                    Text("Nothing is connected yet. Connect a source below.")
                        .font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.55))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 16)
                }
                ForEach(Array(connected.enumerated()), id: \.element) { i, kind in
                    if i > 0 { Hairline() }
                    AccountRow(kind: kind, feed: feed, model: model)
                    if kind == .claude, terminal, feed.settings.terminalConnected {
                        SourceRow(source: .terminal, feed: feed, nested: true)
                    }
                }
                if !connected.isEmpty {
                    Hairline()
                    RefreshRow(action: onRefresh)
                }
            }
            if !off.isEmpty || (terminal && !feed.settings.terminalConnected) {
                SettingsGroup(title: "Not connected",
                              note: "Ebbrim reads only what these apps already keep on this Mac. It never asks for a password or holds a token.") {
                    ForEach(Array(off.enumerated()), id: \.element) { i, kind in
                        if i > 0 { Hairline() }
                        SourceRow(source: kind == .claude ? .claudeDesktop : .codex, feed: feed)
                    }
                    if terminal, !feed.settings.terminalConnected {
                        if !off.isEmpty { Hairline() }
                        SourceRow(source: .terminal, feed: feed)
                    }
                }
            }
        }
    }
}

/// Reads every source again, and says it is doing so.
private struct RefreshRow: View {
    let action: () -> Void
    @State private var busy = false
    var body: some View {
        HStack(spacing: 12) {
            Text("Ebbrim reads these by itself. Refresh to do it now.")
                .font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.55))
            Spacer(minLength: 12)
            PillButton(title: busy ? "Reading…" : "Refresh") {
                guard !busy else { return }
                busy = true; action()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { busy = false }
            }
        }
        .padding(.vertical, 12)
    }
}

/// A connected source: icon, its name (yours, if you gave it one), what
/// Ebbrim reads and how fresh it is, rename and Disconnect.
private struct AccountRow: View {
    let kind: ProviderKind
    @ObservedObject var feed: UsageFeed
    @ObservedObject var model: NotchModel
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var source: SetupSource { kind == .claude ? .claudeDesktop : .codex }
    private var name: String { model.names[kind] ?? source.title }
    private var note: (text: String, problem: Bool)? { SourceNote.of(source, feed: feed) }

    private func detail(_ now: Date) -> String {
        if let note { return note.text }
        let what = kind == .claude ? "From the usage record Claude Desktop keeps on this Mac."
                                   : "From the Codex app, with Codex's own login."
        guard let at = feed.providers.first(where: { $0.kind == kind })?.capturedAt else { return what }
        let m = Int(now.timeIntervalSince(at) / 60)
        let age = m < 1 ? "just now" : m < 60 ? "\(m) min ago" : "\(m / 60) h ago"
        return "\(what) Updated \(age)."
    }

    var body: some View {
        HStack(spacing: 12) {
            SourceIcon(source: source, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                if editing {
                    TextField(source.title, text: $draft)
                        .textFieldStyle(.plain)
                        .font(SetupStyle.rowTitle).foregroundStyle(.white)
                        .focused($focused)
                        .onSubmit(commit)
                        .onExitCommand { editing = false }
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: 0.5))
                        .frame(maxWidth: 220)
                        .onChange(of: focused) { _, f in if !f { commit() } }
                } else {
                    HStack(spacing: 6) {
                        Text(name).font(SetupStyle.rowTitle).foregroundStyle(.white)
                        if model.names[kind] != nil {
                            Text(source.title).font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.45))
                        }
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if note?.problem == true {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(Theme.yellow)
                    }
                    TimelineView(.periodic(from: .now, by: 30)) { t in
                        Text(detail(t.date)).font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.55))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            IconButton(symbol: "pencil", help: "Rename \(source.title)") {
                draft = name; editing = true
                DispatchQueue.main.async { focused = true }
            }
            PillButton(title: "Disconnect") {
                feed.perform(kind == .claude ? .setClaude(false) : .setCodex(false))
            }
            .accessibilityLabel("Disconnect \(source.title)")
        }
        .padding(.vertical, 12)
    }

    private func commit() {
        guard editing else { return }
        editing = false
        let n = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        model.names[kind] = (n.isEmpty || n == source.title) ? nil : n
    }
}

/// A small square icon button (rename and the like).
private struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(hover ? 0.95 : 0.55))
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(hover ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: Appearance

/// Everything the notch can hold, one switch each. Claude and Codex also drag
/// into the order the notch draws them in.
private struct NotchContent: View {
    @ObservedObject var feed: UsageFeed
    @ObservedObject var model: NotchModel
    @ObservedObject var chats: ChatStore

    private func connected(_ k: ProviderKind) -> Bool {
        k == .claude ? feed.settings.claudeEnabled : feed.settings.codexEnabled
    }

    /// Two connected accounts have an order to choose; the other rows line up with their handles.
    private var handles: Bool { model.order.filter(connected).count > 1 }

    var body: some View {
        let moves = handles
        SettingsGroup(title: "What it shows",
                      note: (moves ? "Drag Claude or Codex to change their order. " : "")
                        + "A hidden account is still read, but stays out of the notch and raises no alerts.") {
            ForEach(Array(model.order.enumerated()), id: \.element) { i, kind in
                if i > 0 { Hairline() }
                ProviderShowRow(kind: kind, connected: connected(kind), moves: moves, model: model)
            }
            Hairline()
            row(Image(systemName: "ellipsis.bubble"), "Chats", "How many work, and a mark when one waits for you.",
                chats.showChip) { chats.showChip = $0 }
            Hairline()
            row(Image(nsImage: Marks.database), "Local servers", "Dev servers on this Mac. Off stops the search.",
                feed.settings.serversEnabled) { feed.perform(.setServers($0)) }
        }
    }

    private func row(_ icon: Image, _ title: String, _ detail: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 12) {
            if handles { Color.clear.frame(width: 16, height: 1) }
            icon.font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
                .modifier(IconTile(size: 28))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(SetupStyle.rowTitle).foregroundStyle(.white)
                Text(detail).font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 12)
            SetupToggle(isOn: on, label: "Show \(title)", onChange: set)
        }
        .padding(.vertical, 11)
    }
}

/// Claude or Codex in "What it shows": handle, icon, name, switch. The whole
/// row drags. One that isn't connected says so instead of a dead switch.
private struct ProviderShowRow: View {
    let kind: ProviderKind
    let connected: Bool
    let moves: Bool
    @ObservedObject var model: NotchModel
    @State private var dropOver = false

    private var source: SetupSource { kind == .claude ? .claudeDesktop : .codex }
    private var name: String { model.names[kind] ?? source.title }

    var body: some View {
        let line = HStack(spacing: 12) {
            if moves {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.35))
                    .frame(width: 16)
                    .help("Drag to reorder")
            }
            SourceIcon(source: source, size: 28).opacity(connected ? 1 : 0.4)
            Text(name).font(SetupStyle.rowTitle).foregroundStyle(.white.opacity(connected ? 1 : 0.5))
            Spacer(minLength: 12)
            if connected {
                SetupToggle(isOn: !model.hiddenKinds.contains(kind), label: "Show \(source.title)") { on in
                    if on { model.hiddenKinds.remove(kind) } else { model.hiddenKinds.insert(kind) }
                }
            } else {
                Text("Not connected").font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.45))
            }
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        if moves {
            line
                .background(alignment: .top) {
                    // where a dragged row will land
                    Rectangle().fill(.white.opacity(dropOver ? 0.6 : 0)).frame(height: 1.5).offset(y: -1)
                }
                .draggable(kind.rawValue) {
                    HStack(spacing: 8) {
                        ProviderLogo(kind: kind, size: 14, color: .white)
                        Text(name).font(SetupStyle.rowTitle).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let from = items.first.flatMap(ProviderKind.init(rawValue:)), from != kind else { return false }
                    withAnimation(.smooth(duration: 0.25)) { model.move(from, to: kind) }
                    return true
                } isTargeted: { dropOver = $0 }
        } else {
            line
        }
    }
}

// MARK: Chats

/// Which apps' chats Ebbrim reads.
private struct ChatsPane: View {
    @ObservedObject var chats: ChatStore
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup(title: "Read chats from",
                          note: "Ebbrim reads the files these apps already keep on this Mac. It sends nothing anywhere.") {
                ToggleRow(title: "Claude Code in Claude Desktop", detail: "Each chat's title, the question it asks you, and whether you opened it since.",
                          isOn: chats.claudeOn) { chats.claudeOn = $0 }
                Hairline()
                ToggleRow(title: "Claude Code in a terminal", detail: "The sessions open right now. A finished one waits for you for 15 minutes.",
                          isOn: chats.terminalOn) { chats.terminalOn = $0 }
                Hairline()
                ToggleRow(title: "Codex", detail: "Working and finished. Codex keeps no \u{201C}opened\u{201D} mark, so a finished chat shows for an hour.",
                          isOn: chats.codexOn) { chats.codexOn = $0 }
                Hairline()
                ToggleRow(title: "Claude chats", detail: "Plain chats in Claude Desktop. The ones you've read are under Recent.",
                          isOn: chats.claudeChatsOn) { chats.claudeChatsOn = $0 }
                Hairline()
                ToggleRow(title: "ChatGPT", detail: "Plain chats in the ChatGPT app. After an hour they are under Recent.",
                          isOn: chats.chatGPTOn) { chats.chatGPTOn = $0 }
            }
            SettingsGroup(title: "Agents") {
                ToggleRow(title: "Count a chat's agents", detail: "Shows how many run, and a chat counts as working until they finish.",
                          isOn: chats.detailsOn) { chats.detailsOn = $0 }
            }
        }
    }
}

// MARK: Notifications

/// What makes the notch speak up, with which sound, and for how long.
private struct NotificationsPane: View {
    @ObservedObject var chats: ChatStore
    @ObservedObject var alerts: ActivityTracker
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup(title: "Chats") {
                ToggleRow(title: "When a chat needs you", detail: "It ended with a question, or needs your permission to go on.",
                          isOn: chats.notifyAsks) { chats.notifyAsks = $0 }
                if chats.notifyAsks { SoundRow(name: "a chat needs you", selection: $chats.soundAsks, play: chats.play) }
                Hairline()
                ToggleRow(title: "When a chat finishes", detail: "Done, and nothing asked.",
                          isOn: chats.notifyDone) { chats.notifyDone = $0 }
                if chats.notifyDone { SoundRow(name: "a chat finishes", selection: $chats.soundDone, play: chats.play) }
                if chats.notifyAsks || chats.notifyDone {
                    Hairline()
                    PlainRow(title: "Stays out for", detail: "Long enough to read the chat's name.") {
                        Segments(options: [3, 5, 10], label: { "\($0) s" }, selection: chats.islandSeconds) { chats.islandSeconds = $0 }
                    }
                }
            }
            SettingsGroup(title: "Limits",
                          note: "At most twice for each limit: when your pace would use it up early, and when it is nearly gone.") {
                ToggleRow(title: "When a limit runs low", detail: "What is left, and when it resets.",
                          isOn: alerts.alertsOn) { alerts.alertsOn = $0 }
                if alerts.alertsOn { SoundRow(name: "a limit runs low", selection: $alerts.sound, play: chats.play) }
            }
            SettingsGroup {
                PlainRow(title: "Try it", detail: "Shows what a chat that needs you looks and sounds like.") {
                    PillButton(title: "Send a test") { chats.test() }
                }
            }
        }
        .animation(.smooth(duration: 0.2), value: [chats.notifyAsks, chats.notifyDone, alerts.alertsOn])
    }
}

/// A title, a line under it, and the switch.
private struct ToggleRow: View {
    let title: String
    let detail: String
    let isOn: Bool
    let set: (Bool) -> Void
    var body: some View {
        PlainRow(title: title, detail: detail) { SetupToggle(isOn: isOn, label: title, onChange: set) }
    }
}

/// The sound of the alert above it, with a button to hear it.
private struct SoundRow: View {
    let name: String
    @Binding var selection: String
    let play: (String) -> Void
    static let sounds = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse",
                         "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]
    var body: some View {
        HStack(spacing: 10) {
            Text("Sound").font(SetupStyle.rowBody).foregroundStyle(.white.opacity(0.55))
            Spacer(minLength: 12)
            Picker("Sound when \(name)", selection: $selection) {
                Text("None").tag("")
                ForEach(Self.sounds, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            Button { play(selection) } label: {
                Image(systemName: "play.circle").font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.white.opacity(selection.isEmpty ? 0.25 : 0.7))
            }
            .buttonStyle(.plain)
            .disabled(selection.isEmpty)
            .help("Play")
            .accessibilityLabel("Play the sound when \(name)")
        }
        .padding(.top, -4).padding(.bottom, 12)
    }
}

/// A small segmented choice in Ebbrim's white.
struct Segments<T: Hashable>: View {
    let options: [T]
    let label: (T) -> String
    let selection: T
    let set: (T) -> Void
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                let on = o == selection
                Button { set(o) } label: {
                    Text(label(o)).font(.custom("Inter", size: 12).weight(on ? .semibold : .medium))
                        .foregroundStyle(on ? Color(white: 0.055) : .white.opacity(0.7))
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(on ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
