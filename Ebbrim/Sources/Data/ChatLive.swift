import Foundation

/// An agent a chat started and that is at work right now.
struct ChatAgent: Identifiable, Equatable {
    let id: String
    let task: String         // "Map what Design can already do"
    let since: Date
}

/// A Claude Code process that is running now, from `~/.claude/sessions/<pid>.json`:
/// which chats are open, in Claude Desktop and in a terminal alike. Only the
/// `.json` files are read; the `.key` files next to them are never opened.
struct LiveSession: Equatable {
    let pid: Int32
    let sessionId: String        // names the transcript
    let desktopId: String?       // Claude Desktop's own id ("local_…"); nil in a terminal
    let name: String
    let cwd: String
    let busy: Bool
    let since: Date              // when the status last changed

    static let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/sessions")

    static func parse(_ data: Data) -> LiveSession? {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let pid = (d["pid"] as? NSNumber)?.int32Value, let sid = d["sessionId"] as? String,
              (d["kind"] as? String ?? "interactive") == "interactive" else { return nil }
        let ms = (d["statusUpdatedAt"] as? NSNumber) ?? (d["startedAt"] as? NSNumber)
        return LiveSession(pid: pid, sessionId: sid, desktopId: d["hostSessionId"] as? String,
                           name: ClaudeDesktopChats.clean(d["name"] as? String) ?? "",
                           cwd: d["cwd"] as? String ?? "", busy: (d["status"] as? String) == "busy",
                           since: Date(timeIntervalSince1970: (ms?.doubleValue ?? 0) / 1000))
    }

    /// The process is still there (a crashed one leaves its file behind).
    static func isAlive(_ pid: Int32) -> Bool { pid > 0 && (kill(pid, 0) == 0 || errno == EPERM) }

    /// A finished terminal chat counts as yours this long: a terminal keeps no
    /// "opened" mark, so after that it is simply open.
    static let doneFor: TimeInterval = 15 * 60

    /// `finished`: this run of Ebbrim saw the chat's turn end.
    func item(finished: Bool, now: Date) -> ChatItem {
        let place = (cwd as NSString).lastPathComponent
        let state: ChatItem.State = busy ? .working
            : finished && now.timeIntervalSince(since) < Self.doneFor ? .done : .seen
        return ChatItem(id: "claude:" + (desktopId ?? sessionId), kind: .claude, title: name.isEmpty ? place : name,
                        place: place, state: state, detail: place, since: since,
                        session: sessionId, terminal: desktopId == nil ? pid : nil)
    }
}

/// The agents a chat has at work, from the files Claude Code keeps next to its
/// transcript (`~/.claude/projects/<folder>/<session>/subagents`). Read on this
/// Mac, shown on this Mac, never stored.
enum ChatActivity {
    static let projects = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")
    /// An agent silent for this long is taken as finished.
    static let agentTimeout: TimeInterval = 3 * 60

    /// A finished agent's file ends with its closing answer.
    static func hasEnded(_ tail: Data) -> Bool {
        for line in tail.split(separator: 0x0A).reversed() {
            guard let d = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  let t = d["type"] as? String, t == "assistant" || t == "user" else { continue }
            return t == "assistant" && ((d["message"] as? [String: Any])?["stop_reason"] as? String) == "end_turn"
        }
        return false
    }

    /// The last `bytes` of a file (its first, cut line fails to parse and is skipped).
    static func tail(_ url: URL, _ bytes: UInt64) -> Data? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        guard let end = try? h.seekToEnd() else { return nil }
        try? h.seek(toOffset: end > bytes ? end - bytes : 0)
        return try? h.readToEnd()
    }

    /// Where a session's transcript lives. Claude Code names the folder after
    /// the chat's first directory, which may no longer be the current one.
    static func transcript(_ session: String, in root: URL = projects) -> URL? {
        let fm = FileManager.default
        // A chat that moved to another worktree has one in each folder: the
        // one still being written is the newest.
        var best: (URL, Date)?
        for dir in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            let f = dir.appendingPathComponent(session + ".jsonl")
            guard let m = (try? fm.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date else { continue }
            if best.map({ m > $0.1 }) ?? true { best = (f, m) }
        }
        return best?.0
    }

    /// The agents at work for a chat, oldest first.
    static func agents(of transcript: URL, now: Date) -> [ChatAgent] {
        let dir = transcript.deletingPathExtension().appendingPathComponent("subagents")
        let keys: [URLResourceKey] = [.contentModificationDateKey, .creationDateKey]
        var out: [ChatAgent] = []
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)) ?? []
        where f.pathExtension == "jsonl" && f.lastPathComponent.hasPrefix("agent-") {
            guard let v = try? f.resourceValues(forKeys: Set(keys)), let m = v.contentModificationDate,
                  now.timeIntervalSince(m) < agentTimeout,
                  let end = tail(f, 64 * 1024), !hasEnded(end) else { continue }
            let meta = (try? Data(contentsOf: f.deletingPathExtension().appendingPathExtension("meta.json")))
                .flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
            let id = f.deletingPathExtension().lastPathComponent
            out.append(ChatAgent(id: id, task: ClaudeDesktopChats.clean(meta?["description"] as? String) ?? "Agent",
                                 since: v.creationDate ?? m))
        }
        return out.sorted { $0.since < $1.since }
    }
}
