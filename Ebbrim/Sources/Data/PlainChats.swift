import Foundation
import SQLite3

// Ordinary chats, next to the coding ones: claude.ai chats as Claude Desktop
// lists them, and ChatGPT's. Read from files those apps already keep on this
// Mac: no token, no network, nothing written.

/// The card's Recent: the newest plain chats with no news, so one is always a
/// click away. The ones with news all stay.
func keepRecent(_ plain: [ChatItem], _ n: Int = 3) -> [ChatItem] {
    plain.filter { $0.state != .recent } + plain.filter { $0.state == .recent }.sorted { $0.since > $1.since }.prefix(n)
}

/// Claude Desktop keeps the newest page of its chat list in the same HTTP cache
/// Ebbrim reads the limits from: per chat its name, a summary, when it last
/// changed (`updated_at`), when Claude's last answer was ready
/// (`last_settled_at`) and when you last read it (`last_read_at`). The list is
/// only as fresh as Desktop's last look at it.
enum ClaudeChatList {
    struct Row: Equatable {
        let id: String, title: String, summary: String?, project: String?
        let updated: Date
        let settled: Date?, read: Date?
    }
    /// The three times of one answer are set a moment apart.
    static let slack: TimeInterval = 5

    /// The first page of the main list; not the starred or the archived one.
    static func isListKey(_ key: String) -> Bool {
        guard let q = key.range(of: "/chat_conversations_v2?") else { return false }
        let args = key[q.upperBound...].split(separator: "&")
        return args.contains("offset=0") && !args.contains("archived=true") && !args.contains("starred=true")
    }
    /// The account's organization, from the address.
    static func organization(_ key: String) -> String? {
        guard let a = key.range(of: "/organizations/") else { return nil }
        return key[a.upperBound...].split(separator: "/").first.map(String.init)
    }

    static func rows(_ json: Data) -> [Row]? {
        guard let d = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let list = d["data"] as? [[String: Any]] else { return nil }
        return list.compactMap { c in
            guard let id = c["uuid"] as? String, let updated = date(c["updated_at"]),
                  c["is_archived"] as? Bool != true, c["is_temporary"] as? Bool != true else { return nil }
            return Row(id: id, title: ClaudeDesktopChats.clean(c["name"] as? String) ?? "Untitled chat",
                       summary: ClaudeDesktopChats.clean(c["summary"] as? String),
                       project: ClaudeDesktopChats.clean((c["project"] as? [String: Any])?["name"] as? String),
                       updated: updated, settled: date(c["last_settled_at"]), read: date(c["last_read_at"]))
        }
    }

    /// News is an answer under way, or one you haven't read; the rest is recent.
    static func item(_ r: Row, now: Date) -> ChatItem {
        let place = r.project ?? ""
        func chat(_ s: ChatItem.State, _ detail: String, _ since: Date) -> ChatItem {
            ChatItem(id: "claude:" + r.id, kind: .claude, title: r.title, place: place, state: s, detail: detail, since: since)
        }
        // Changed after the last answer: you wrote, and Claude is on it.
        let recent = chat(.recent, place, r.updated)
        guard let end = r.settled, r.updated.timeIntervalSince(end) <= slack else {
            return now.timeIntervalSince(r.updated) < ClaudeDesktopChats.workingTimeout ? chat(.working, place, r.updated) : recent
        }
        guard now.timeIntervalSince(end) < ClaudeDesktopChats.doneFor else { return recent }
        if let read = r.read, read.timeIntervalSince(end) > -slack { return recent }
        return chat(.done, r.summary.map(ClaudeDesktopChats.oneLine) ?? place, end)
    }

    private static let precise: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let plain = ISO8601DateFormatter()
    private static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        return precise.date(from: s) ?? plain.date(from: s)
    }

    /// Finds the list in the cache and reads it again only when it changed.
    /// Used from one queue.
    final class Reader {
        private struct Page { let modified: Date, at: Date, organization: String, rows: [Row] }
        private var pages: [URL: Page] = [:]
        private var known = Set<URL>()
        private var scanned: Date?

        func read(now: Date, in dir: URL = DesktopCacheSource.defaultDir) -> [ChatItem] {
            // Looking through the whole folder takes a while; the list keeps its
            // file, so a known one only needs a look at its date.
            if scanned.map({ now.timeIntervalSince($0) > (known.isEmpty ? 60 : 300) }) ?? true {
                known.formUnion(DesktopCacheSource.scan(dir, limit: scanned == nil ? 3000 : 800, matching: ClaudeChatList.isListKey))
                scanned = now
            }
            for url in known {
                guard let m = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {
                    known.remove(url); pages[url] = nil; continue
                }
                if pages[url]?.modified == m { continue }
                // Caught half-written it keeps the last page and is read next time.
                guard let file = try? Data(contentsOf: url), let entry = SimpleCacheEntry.parse(file),
                      let json = Zstd.decompress(entry.body), let rows = ClaudeChatList.rows(json) else { continue }
                pages[url] = Page(modified: m, at: entry.date ?? m, organization: ClaudeChatList.organization(entry.key) ?? "", rows: rows)
            }
            // The app asks for the list in a few ways: the newest answer counts.
            var newest: [String: Page] = [:]
            for p in pages.values where newest[p.organization].map({ $0.at < p.at }) ?? true { newest[p.organization] = p }
            return newest.values.flatMap(\.rows).map { ClaudeChatList.item($0, now: now) }
        }
    }
}

/// The ChatGPT app keeps a catalogue of your chats in `~/.codex/sqlite/codex.db`
/// (`local_thread_catalog`): name, when it last changed, and a status while
/// there is one to tell. The app looks at a chat now and then, so a short answer
/// may never show as being written; a chat that changed within `doneFor` counts
/// as news then, like a Codex one, and is only recent after.
enum ChatGPTChats {
    static let database = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex/sqlite/codex.db")
    static let doneFor = CodexChats.doneFor
    /// The app's own names for the numbers: streaming, unread, voice busy.
    enum Status { static let streaming = 3, unread = 4, voiceBusy = 6 }

    struct Row: Equatable { let id: String, title: String?, updated: Date, status: Int? }

    static func rows(_ db: URL = database) -> [Row] {
        SQLiteFile.rows(db, """
            SELECT thread_id, display_title, source_updated_at, chatgpt_async_status FROM local_thread_catalog
            WHERE source_kind = 'chatgpt'
            ORDER BY source_updated_at DESC LIMIT 50
            """) { s in
            guard let id = SQLiteFile.text(s, 0) else { return nil }
            return Row(id: id, title: SQLiteFile.text(s, 1), updated: Date(timeIntervalSince1970: sqlite3_column_double(s, 2)),
                       status: sqlite3_column_type(s, 3) == SQLITE_NULL ? nil : Int(sqlite3_column_int(s, 3)))
        } ?? []
    }

    static func item(_ r: Row, now: Date) -> ChatItem {
        let age = now.timeIntervalSince(r.updated), state: ChatItem.State
        switch r.status {
        case Status.streaming?, Status.voiceBusy?:
            state = age < ClaudeDesktopChats.workingTimeout ? .working : .recent
        case Status.unread?: state = age < ClaudeDesktopChats.doneFor ? .done : .recent
        default: state = age < doneFor ? .done : .recent
        }
        return ChatItem(id: "codex:" + r.id, kind: .codex, title: ClaudeDesktopChats.clean(r.title) ?? "ChatGPT chat",
                        place: "ChatGPT", state: state, detail: "ChatGPT", since: r.updated)
    }

    static func read(now: Date) -> [ChatItem] { rows().map { item($0, now: now) } }
}

extension CodexChats {
    /// Threads used within a day, wherever their file lies: a thread keeps the
    /// folder of the day it began, so one taken up again is not in today's.
    static func recentFiles(now: Date, home: URL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex")) -> [URL] {
        let states = ((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? [])
            .filter { $0.hasPrefix("state_") && $0.hasSuffix(".sqlite") }
        func number(_ n: String) -> Int { Int(n.dropFirst(6).dropLast(7)) ?? -1 }
        guard let newest = states.max(by: { number($0) < number($1) }) else { return [] }
        return SQLiteFile.rows(home.appendingPathComponent(newest), """
            SELECT rollout_path FROM threads
            WHERE archived = 0 AND updated_at > \(Int(now.timeIntervalSince1970) - 86400) LIMIT 50
            """) { SQLiteFile.text($0, 0).map { URL(fileURLWithPath: $0) } } ?? []
    }
}

/// Another app's database, read without touching one of its files: with a live
/// journal next to it through that journal, else as a plain, unchanging file.
enum SQLiteFile {
    /// nil when it can't be read, or no longer has these columns.
    static func rows<T>(_ db: URL, _ sql: String, _ map: (OpaquePointer?) -> T?) -> [T]? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: db.path),
              let path = db.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        let mode = fm.fileExists(atPath: db.path + "-wal") ? "readonly_shm=1" : "immutable=1"
        var h: OpaquePointer?, s: OpaquePointer?
        defer { sqlite3_finalize(s); sqlite3_close(h) }
        guard sqlite3_open_v2("file:\(path)?mode=ro&\(mode)", &h, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(h, 200)
        guard sqlite3_prepare_v2(h, sql, -1, &s, nil) == SQLITE_OK else { return nil }
        var out: [T] = []
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: if let v = map(s) { out.append(v) }
            case SQLITE_DONE: return out
            default: return nil
            }
        }
    }
    static func text(_ s: OpaquePointer?, _ column: Int32) -> String? { sqlite3_column_text(s, column).map { String(cString: $0) } }
}
