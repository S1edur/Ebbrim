import Foundation

/// One chat of Claude (the Code tab, a terminal, or a plain chat), Codex or ChatGPT, as the Chats card and the
/// chat island show it. Read from files those apps already keep on this Mac:
/// no token, no network, nothing written.
struct ChatItem: Identifiable, Equatable {
    enum State: Int, Equatable, Comparable {
        case asks = 0       // finished its turn with a question or a permission for you
        case done = 1       // finished its turn, nothing asked, you haven't opened it since
        case working = 2    // a turn is running
        case seen = 3       // finished, and you opened it after
        case recent = 4     // a plain chat with no news: not open anywhere, only listed
        static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue }
        /// Your turn: it waits for you (asked, or finished and not seen yet).
        var isYourTurn: Bool { self == .asks || self == .done }
    }

    let id: String
    let kind: ProviderKind
    let title: String
    let place: String        // worktree or folder name
    var state: State
    let detail: String       // the question, the summary, or the place
    let since: Date          // turn start while working, turn end once finished
    var session: String? = nil       // Claude Code's session: names its transcript
    var terminal: Int32? = nil       // the process, for a chat that runs in a terminal
    var app: String? = nil           // the terminal app it runs in ("Rex", "Terminal")
    var agents: [ChatAgent] = []     // the agents working for it

    /// Opens this very chat in its app; nil for a terminal chat or an odd id.
    /// Both apps make these links themselves (Claude in its Dock menu, Codex
    /// for "Copy link"); neither documents them, so the app is the fallback.
    var link: URL? {
        guard terminal == nil, let colon = id.firstIndex(of: ":") else { return nil }
        let own = String(id[id.index(after: colon)...])
        guard !own.isEmpty, own.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        switch kind {
        case .claude: return URL(string: own.hasPrefix("local_") ? "claude://code/continue?session=\(own)" : "claude://claude.ai/chat/\(own)")
        case .codex: return URL(string: "codex://threads/\(own)")
        }
    }
}

/// Claude Desktop keeps one JSON per Code-tab session in
/// `~/Library/Application Support/Claude/claude-code-sessions/<account>/<org>/local_*.json`:
/// its title, worktree, when the last turn started and ended, a short summary
/// with a status (`blocked` = it asks you something, with the question in
/// `needs_action`), and when you last had the chat open (`lastFocusedAt`).
enum ClaudeDesktopChats {
    static let folder = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")

    /// A running turn with no sign of life for this long is treated as gone.
    static let workingTimeout: TimeInterval = 20 * 60
    /// Finished turns older than this are left out; a quiet "done" sooner.
    static let maxAge: TimeInterval = 24 * 3600
    static let doneFor: TimeInterval = 8 * 3600

    static func parse(_ data: Data, now: Date) -> ChatItem? {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sid = d["sessionId"] as? String else { return nil }
        if (d["isArchived"] as? Bool) == true { return nil }
        func ms(_ k: String) -> Date? {
            (d[k] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        }
        let user = ms("latestUserFrameAt"), edge = ms("lastTurnEdgeAt")
        let activity = ms("lastActivityAt") ?? edge ?? user
        let focus = ms("lastFocusedAt")
        let title = clean(d["title"] as? String) ?? "Untitled chat"
        let session = d["cliSessionId"] as? String
        let place = clean(d["worktreeName"] as? String)
            ?? (d["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? ""

        // The turn has ended once its edge is later than your last message.
        let finished: Bool
        if let e = edge { finished = user.map { e.timeIntervalSince($0) > 1 } ?? true } else { finished = false }

        if !finished {
            guard let start = user ?? activity, let a = activity,
                  now.timeIntervalSince(a) < workingTimeout else { return nil }
            return ChatItem(id: "claude:" + sid, kind: .claude, title: title, place: place,
                            state: .working, detail: place, since: start, session: session)
        }
        guard let end = edge, now.timeIntervalSince(end) < maxAge else { return nil }
        let summary = d["postTurnSummary"] as? [String: Any]
        let current = (d["postTurnSummaryFor"] as? String).map { $0 == (d["lastAssistantUuid"] as? String) } ?? true
        let status = current ? summary?["status_category"] as? String : nil
        let question = clean(summary?["needs_action"] as? String)
        let statusDetail = current ? clean(summary?["status_detail"] as? String) : nil
        let report = clean((d["turnWrapUp"] as? [String: Any])?["description"] as? String) ?? clean(d["lastTurnReport"] as? String)
        let awaiting = d["interruptedAwaitingPerson"].map { !($0 is NSNull) } ?? false

        var state: ChatItem.State = (status == "blocked" || awaiting) ? .asks : .done
        if let f = focus, f > end { state = .seen }
        // A finished chat left unopened this long has stopped being news.
        if state == .done, now.timeIntervalSince(end) > doneFor { return nil }
        let detail: String
        if state == .asks {
            detail = question ?? statusDetail ?? (awaiting ? "Needs your permission to go on." : report ?? place)
        } else {
            detail = statusDetail ?? report ?? place
        }
        return ChatItem(id: "claude:" + sid, kind: .claude, title: title, place: place,
                        state: state, detail: oneLine(detail), since: end, session: session)
    }

    static func isArchived(_ data: Data) -> Bool {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["isArchived"] as? Bool ?? false
    }

    static func clean(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }
    static func oneLine(_ s: String) -> String {
        s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "  ", with: " ")
    }
}

/// Codex writes each thread to `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`
/// (`task_started` / `task_complete` events, the last answer included) and
/// names threads in `~/.codex/session_index.jsonl`. Codex keeps no "opened"
/// mark, so a finished Codex chat counts as yours for `doneFor`, then drops.
enum CodexChats {
    static let sessions = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex/sessions")
    static let index = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex/session_index.jsonl")
    static let doneFor: TimeInterval = 60 * 60

    /// Thread id → name, the last line for an id winning.
    static func titles(_ data: Data) -> [String: String] {
        var out: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            guard let d = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let id = d["id"] as? String, let name = d["thread_name"] as? String else { continue }
            out[id] = name
        }
        return out
    }

    static func parse(_ data: Data, titles: [String: String], modified: Date, now: Date) -> ChatItem? {
        var id: String?, cwd: String?
        var lastKind: String?, started: Date?, completed: Date?, answer: String?
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            // Cheap skip: only the few lines that matter are decoded.
            guard line.contains("session_meta") || line.contains("task_started")
                    || line.contains("task_complete") || line.contains("turn_aborted") else { continue }
            guard let d = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let p = d["payload"] as? [String: Any] else { continue }
            if (d["type"] as? String) == "session_meta" {
                id = p["id"] as? String; cwd = p["cwd"] as? String
                continue
            }
            guard (d["type"] as? String) == "event_msg", let t = p["type"] as? String else { continue }
            func sec(_ k: String) -> Date? {
                if let n = p[k] as? NSNumber { return Date(timeIntervalSince1970: n.doubleValue) }
                if let s = p[k] as? String, let v = Double(s) { return Date(timeIntervalSince1970: v) }
                return nil
            }
            switch t {
            case "task_started": lastKind = t; started = sec("started_at") ?? started
            case "task_complete": lastKind = t; completed = sec("completed_at") ?? modified
                answer = p["last_agent_message"] as? String
            case "turn_aborted": lastKind = t; completed = modified
            default: break
            }
        }
        guard let tid = id, let kind = lastKind else { return nil }
        let title = ClaudeDesktopChats.clean(titles[tid]) ?? "Codex chat"
        let place = cwd.map { ($0 as NSString).lastPathComponent } ?? ""
        if kind == "task_started" {
            guard now.timeIntervalSince(modified) < ClaudeDesktopChats.workingTimeout else { return nil }
            return ChatItem(id: "codex:" + tid, kind: .codex, title: title, place: place,
                            state: .working, detail: place, since: started ?? modified)
        }
        guard kind == "task_complete", let end = completed, now.timeIntervalSince(end) < doneFor else { return nil }
        let first = answer.flatMap { $0.split(separator: "\n").first.map(String.init) }
        let detail = ClaudeDesktopChats.clean(first?.replacingOccurrences(of: "**", with: "")) ?? place
        return ChatItem(id: "codex:" + tid, kind: .codex, title: title, place: place,
                        state: .done, detail: detail, since: end)
    }
}

/// Joins the chats Claude Desktop lists with the sessions running right now:
/// - a Desktop chat you have seen stays only while it is open;
/// - an open chat too old for the list, and every terminal chat, joins from
///   its session.
/// `listed`: Desktop chats the list already speaks for (shown, or archived).
/// `finished`: terminal sessions whose turn ended while Ebbrim watched.
func mergeLive(_ desktop: [ChatItem], live: [LiveSession], listed: Set<String>, terminals: Bool,
               finished: Set<String>, now: Date) -> [ChatItem] {
    let open = Set(live.compactMap(\.desktopId))
    // No session files at all (an older Claude Code): keep the recently seen.
    var out = desktop.filter { c in
        guard c.state == .seen else { return true }
        return live.isEmpty ? now.timeIntervalSince(c.since) < 2 * 3600 : open.contains(String(c.id.dropFirst("claude:".count)))
    }
    for s in live {
        if let d = s.desktopId { if listed.contains(d) { continue } } else if !terminals { continue }
        out.append(s.item(finished: finished.contains(s.sessionId), now: now))
    }
    return out
}

/// The Chats card's order: asks first, then finished, working, seen, recent;
/// newest first inside each.
func sortChats(_ items: [ChatItem]) -> [ChatItem] {
    items.sorted { a, b in a.state != b.state ? a.state < b.state : a.since > b.since }
}

/// What changed between two readings that deserves the island: a chat that
/// just finished its turn (asking you or not). The first reading only sets
/// the baseline, so launching Ebbrim never replays old turns.
func chatTurnEnds(previous: [String: ChatItem]?, current: [ChatItem], now: Date) -> [ChatItem] {
    guard let previous else { return [] }
    return current.filter { c in
        guard c.state.isYourTurn else { return false }
        // From Recent it counts as new: the lists tell late, and old news is no alert.
        if let old = previous[c.id], old.state != .recent { return old.state == .working || (old.state != c.state && c.since > old.since) }
        return now.timeIntervalSince(c.since) < 120          // new, and only just finished
    }
}
