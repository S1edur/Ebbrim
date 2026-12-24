import Foundation
import Combine

/// Reads the chats of Claude Desktop and Codex every few seconds (only files
/// that changed are parsed again) and publishes them for the pill's Chats chip,
/// the Chats card and the chat island. Choices live here too (Settings › Chats,
/// › Notifications and › Appearance), saved in UserDefaults.
final class ChatStore: ObservableObject {
    @Published private(set) var chats: [ChatItem] = []
    /// The chat the island is showing right now (a turn that just ended).
    @Published private(set) var notice: ChatItem? { didSet { if !showChip { onChange?() } } }
    /// The Chats chip is in the notch: always, or only while its alert shows.
    var chipShows: Bool { showChip || notice != nil }

    // MARK: choices
    @Published var claudeOn: Bool { didSet { save("chats.claude", claudeOn); rescan() } }
    @Published var codexOn: Bool { didSet { save("chats.codex", codexOn); rescan() } }
    /// Plain chats: claude.ai's in Claude Desktop, and ChatGPT's.
    @Published var claudeChatsOn: Bool { didSet { save("chats.claude.plain", claudeChatsOn); rescan() } }
    @Published var chatGPTOn: Bool { didSet { save("chats.chatgpt", chatGPTOn); rescan() } }
    /// Claude Code chats running in a terminal.
    @Published var terminalOn: Bool { didSet { save("chats.terminal", terminalOn); rescan() } }
    /// Count the agents a chat has at work.
    @Published var detailsOn: Bool { didSet { save("chats.details", detailsOn); rescan() } }
    @Published var showChip: Bool { didSet { save("chats.chip", showChip); onChange?() } }
    @Published var notifyAsks: Bool { didSet { save("chats.notify.asks", notifyAsks) } }
    @Published var notifyDone: Bool { didSet { save("chats.notify.done", notifyDone) } }
    @Published var soundAsks: String { didSet { save("chats.sound.asks", soundAsks) } }
    @Published var soundDone: String { didSet { save("chats.sound.done", soundDone) } }
    @Published var islandSeconds: Int { didSet { save("chats.island", islandSeconds) } }

    /// Called when the chip's visibility changes (the pill relayouts).
    var onChange: (() -> Void)?
    /// Plays a named system sound ("" = none); set by the app.
    var play: (String) -> Void = { _ in }

    var yourTurn: [ChatItem] { chats.filter { $0.state.isYourTurn } }
    var working: [ChatItem] { chats.filter { $0.state == .working } }

    /// `sample`: fixed chats for checks; the live ones come from `start()`.
    convenience init(sample: [ChatItem]) { self.init(); chats = sample }

    private var timer: Timer?
    private var hideWork: DispatchWorkItem?
    private var cache: [String: (Date, ChatItem?)] = [:]      // path → (modified, parsed)
    private var titles: [String: String] = [:]
    private var titlesModified: Date?
    private var previous: [String: ChatItem]?
    private let claudeList = ClaudeChatList.Reader()
    private let queue = DispatchQueue(label: "ebbrim.chats", qos: .utility)
    private let mock = UsageFeed.isMock
    private var archived: Set<String> = []                     // Desktop chats put away
    private var busyTerminals: Set<String> = [], finishedTerminals: Set<String> = []
    private var transcripts: [String: URL] = [:]               // session → its transcript
    private var apps: [Int32: String?] = [:]                   // terminal chat's process → the app it runs in

    init() {
        let d = UserDefaults.standard
        func b(_ k: String) -> Bool { d.object(forKey: k) as? Bool ?? true }
        claudeOn = b("chats.claude"); codexOn = b("chats.codex"); claudeChatsOn = b("chats.claude.plain"); chatGPTOn = b("chats.chatgpt"); terminalOn = b("chats.terminal"); detailsOn = b("chats.details")
        showChip = b("chats.chip")
        notifyAsks = b("chats.notify.asks"); notifyDone = b("chats.notify.done")
        soundAsks = d.string(forKey: "chats.sound.asks") ?? "Funk"
        soundDone = d.string(forKey: "chats.sound.done") ?? "Glass"
        islandSeconds = d.object(forKey: "chats.island") as? Int ?? 5
    }

    private func save(_ k: String, _ v: Any) { if !mock { UserDefaults.standard.set(v, forKey: k) } }

    func start() {
        guard timer == nil else { return }
        if mock { chats = Self.sample(now: Date()); return }
        rescan()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.rescan() }
    }

    func stop() { timer?.invalidate(); timer = nil }

    /// "Send a test" in Settings: the island as a chat that asks you would show it.
    func test() {
        let c = chats.first(where: { $0.state == .asks }) ?? ChatItem(
            id: "test", kind: .claude, title: "A chat that needs you", place: "",
            state: .asks, detail: "Push this as its own PR, yes or not yet?", since: Date())
        present(c, force: true)
    }

    private func rescan() {
        let claude = claudeOn, codex = codexOn, terminal = terminalOn, details = detailsOn
        let plain = claudeChatsOn, gpt = chatGPTOn
        queue.async { [weak self] in
            guard let self else { return }
            let now = Date()
            var items: [ChatItem] = []
            if claude || terminal {
                let live = self.readLive().filter { claude || $0.desktopId == nil }
                let desktop = claude ? self.readClaude(now: now) : []
                let listed = self.archived.union(desktop.map { String($0.id.dropFirst("claude:".count)) })
                items += mergeLive(desktop, live: live, listed: listed,
                                   terminals: terminal, finished: self.finishedTerminals, now: now)
                items = items.map(self.withApp)
                if details { items = items.map { self.withAgents($0, now: now) } }
            }
            if codex { items += self.readCodex(now: now) }
            items += keepRecent((plain ? self.claudeList.read(now: now) : []) + (gpt ? ChatGPTChats.read(now: now) : []))
            let sorted = sortChats(items)
            DispatchQueue.main.async { self.publish(sorted, now: now) }
        }
    }

    private func publish(_ items: [ChatItem], now: Date) {
        let ended = chatTurnEnds(previous: previous, current: items, now: now)
        previous = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if items != chats { chats = items }
        if let c = ended.first(where: { $0.state == .asks }) ?? ended.first { present(c) }
    }

    private func present(_ c: ChatItem, force: Bool = false) {
        let asks = c.state == .asks
        guard force || (asks ? notifyAsks : notifyDone) else { return }
        notice = c
        play(asks ? soundAsks : soundDone)
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.notice = nil }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(max(2, islandSeconds)), execute: w)
    }

    // MARK: reading (on `queue`)

    private func modified(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private func readLive() -> [LiveSession] {
        let files = (try? FileManager.default.contentsOfDirectory(at: LiveSession.folder, includingPropertiesForKeys: nil)) ?? []
        let live = files.filter { $0.pathExtension == "json" }
            .compactMap { (try? Data(contentsOf: $0)).flatMap(LiveSession.parse) }
            .filter { LiveSession.isAlive($0.pid) }
        // Terminal chats whose turn ended since the last look.
        let busy = Set(live.filter { $0.desktopId == nil && $0.busy }.map(\.sessionId))
        finishedTerminals = finishedTerminals.union(busyTerminals).subtracting(busy)
        busyTerminals = busy
        return live
    }

    /// Names the terminal app a chat runs in (looked up once per process).
    private func withApp(_ c: ChatItem) -> ChatItem {
        guard let pid = c.terminal else { return c }
        if apps[pid] == nil { apps[pid] = .some(TerminalApp.of(pid)?.name) }
        var c = c
        c.app = apps[pid] ?? nil
        return c
    }

    /// Adds the agents working for a chat. A chat whose own turn is over but
    /// whose agents still run is working too.
    private func withAgents(_ c: ChatItem, now: Date) -> ChatItem {
        guard c.state == .working || c.state == .seen, let s = c.session else { return c }
        // Look again when the known one has gone quiet: the chat may have moved.
        let quiet = transcripts[s].flatMap(modified).map { now.timeIntervalSince($0) > 30 } ?? true
        if quiet, c.state == .working { transcripts[s] = ChatActivity.transcript(s) ?? transcripts[s] }
        guard let file = transcripts[s] else { return c }
        var c = c
        c.agents = ChatActivity.agents(of: file, now: now)
        if c.state == .seen, !c.agents.isEmpty { c.state = .working }
        return c
    }

    private func readClaude(now: Date) -> [ChatItem] {
        let fm = FileManager.default
        var out: [ChatItem] = []
        let root = ClaudeDesktopChats.folder
        for a in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            for o in (try? fm.contentsOfDirectory(at: a, includingPropertiesForKeys: nil)) ?? [] {
                for f in (try? fm.contentsOfDirectory(at: o, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
                where f.lastPathComponent.hasPrefix("local_") && f.pathExtension == "json" {
                    guard let m = modified(f), now.timeIntervalSince(m) < ClaudeDesktopChats.maxAge else { continue }
                    if let hit = cache[f.path], hit.0 == m {
                        // unchanged file: re-judge only what depends on the clock
                        if let item = hit.1, item.state == .working,
                           now.timeIntervalSince(m) >= ClaudeDesktopChats.workingTimeout { continue }
                        if let item = hit.1 { out.append(item) }
                        continue
                    }
                    let data = try? Data(contentsOf: f)
                    let item = data.flatMap { ClaudeDesktopChats.parse($0, now: now) }
                    cache[f.path] = (m, item)
                    let id = f.deletingPathExtension().lastPathComponent
                    if let data, item == nil, ClaudeDesktopChats.isArchived(data) { archived.insert(id) } else { archived.remove(id) }
                    if let item { out.append(item) }
                }
            }
        }
        return out
    }

    private func readCodex(now: Date) -> [ChatItem] {
        let fm = FileManager.default
        if let m = modified(CodexChats.index), m != titlesModified, let d = try? Data(contentsOf: CodexChats.index) {
            titles = CodexChats.titles(d); titlesModified = m
        }
        var out: [ChatItem] = []
        let cal = Calendar.current
        // Today's and yesterday's folders hold the new threads; Codex's own list
        // names older ones taken up again.
        var files: [URL] = CodexChats.recentFiles(now: now), known = Set(files.map(\.lastPathComponent))
        for day in [now, now.addingTimeInterval(-86400)] {
            let c = cal.dateComponents([.year, .month, .day], from: day)
            let dir = CodexChats.sessions.appendingPathComponent(
                String(format: "%04d/%02d/%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0))
            files += ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.pathExtension == "jsonl" && known.insert($0.lastPathComponent).inserted }
        }
        for f in files {
            guard let m = modified(f), now.timeIntervalSince(m) < CodexChats.doneFor + ClaudeDesktopChats.workingTimeout else { continue }
            let item: ChatItem?
            if let hit = cache[f.path], hit.0 == m {
                item = hit.1
            } else {
                item = (try? Data(contentsOf: f)).flatMap { CodexChats.parse($0, titles: titles, modified: m, now: now) }
                cache[f.path] = (m, item)
            }
            guard let item else { continue }
            // An unchanged file still ages: drop what the clock has run out on.
            let fresh = item.state == .working
                ? now.timeIntervalSince(m) < ClaudeDesktopChats.workingTimeout
                : now.timeIntervalSince(item.since) < CodexChats.doneFor
            if fresh { out.append(item) }
        }
        return out
    }

    /// `EBBRIM_MOCK=1`: a believable set of chats for previews.
    static func sample(now: Date) -> [ChatItem] {
        sortChats([
            ChatItem(id: "m1", kind: .claude, title: "Checkout page redesign", place: "web-shop",
                     state: .asks, detail: "Push the window guard as its own PR, or not yet?", since: now.addingTimeInterval(-540)),
            ChatItem(id: "m2", kind: .claude, title: "Release notes and a style guide", place: "docs",
                     state: .done, detail: "Notes for 1.4 are written; the style guide has a tone section", since: now.addingTimeInterval(-1020)),
            ChatItem(id: "m3", kind: .claude, title: "Search results: filters", place: "search-filters",
                     state: .working, detail: "search-filters", since: now.addingTimeInterval(-120),
                     agents: [ChatAgent(id: "g1", task: "Map the current filters", since: now.addingTimeInterval(-95)),
                              ChatAgent(id: "g2", task: "Look for slow queries", since: now.addingTimeInterval(-80))]),
            ChatItem(id: "m4", kind: .codex, title: "Tell me about this project", place: "weather-app",
                     state: .working, detail: "weather-app", since: now.addingTimeInterval(-60)),
            ChatItem(id: "m5", kind: .claude, title: "Fix the flaky login test", place: "api", state: .working,
                     detail: "api", since: now.addingTimeInterval(-840), terminal: 1, app: "Rex"),
            ChatItem(id: "m6", kind: .claude, title: "Video review block", place: "site", state: .seen,
                     detail: "site", since: now.addingTimeInterval(-2400)),
            ChatItem(id: "m7", kind: .claude, title: "Image gallery", place: "site", state: .seen,
                     detail: "site", since: now.addingTimeInterval(-7800)),
            ChatItem(id: "m8", kind: .claude, title: "Terminal theme", place: "dotfiles", state: .seen,
                     detail: "dotfiles", since: now.addingTimeInterval(-9000), terminal: 1),
            ChatItem(id: "m9", kind: .claude, title: "Ideas for a mountain trip", place: "", state: .recent,
                     detail: "", since: now.addingTimeInterval(-5400)),
            ChatItem(id: "m10", kind: .codex, title: "Comparing two monitors", place: "ChatGPT", state: .recent,
                     detail: "ChatGPT", since: now.addingTimeInterval(-14000)),
            ChatItem(id: "m11", kind: .claude, title: "A birthday card text", place: "", state: .recent,
                     detail: "", since: now.addingTimeInterval(-90000)),
        ])
    }
}
