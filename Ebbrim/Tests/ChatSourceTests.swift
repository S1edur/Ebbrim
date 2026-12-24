import Foundation

private let now = utc("2026-12-01T12:00:00Z")
private func ms(_ ago: TimeInterval) -> Double { (now.timeIntervalSince1970 - ago) * 1000 }
private func json(_ d: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: d) }

private func session(user: TimeInterval? = 600, edge: TimeInterval? = 300, focus: TimeInterval? = nil,
                     activity: TimeInterval = 300, status: String? = "completed", needs: String = "",
                     detail: String = "Fixed the onboarding", summaryCurrent: Bool = true,
                     archived: Bool = false) -> [String: Any] {
    var d: [String: Any] = ["sessionId": "local_1", "title": "Ebbrim chats", "worktreeName": "notch-ui",
                            "cwd": "/Users/x/shop", "isArchived": archived, "lastActivityAt": ms(activity),
                            "lastAssistantUuid": "a1", "lastTurnReport": "Long report"]
    if let user { d["latestUserFrameAt"] = ms(user) }
    if let edge { d["lastTurnEdgeAt"] = ms(edge) }
    if let focus { d["lastFocusedAt"] = ms(focus) }
    if let status {
        d["postTurnSummary"] = ["status_category": status, "status_detail": detail, "needs_action": needs]
        d["postTurnSummaryFor"] = summaryCurrent ? "a1" : "older"
    }
    return d
}

func chatSourceTests() {
    run("a chat links to itself in its app") {
        func link(_ id: String, _ k: ProviderKind, terminal: Int32? = nil) -> String? {
            ChatItem(id: id, kind: k, title: "", place: "", state: .seen, detail: "", since: Date(), terminal: terminal).link?.absoluteString
        }
        expect(link("claude:local_ab-12", .claude) == "claude://code/continue?session=local_ab-12", "Claude Desktop chat")
        expect(link("codex:0199-ff", .codex) == "codex://threads/0199-ff", "Codex thread")
        expect(link("claude:ab-12", .claude, terminal: 7) == nil, "a terminal chat has no link")
        expect(link("claude:ab-12", .claude) == "claude://claude.ai/chat/ab-12", "a plain Claude chat")
        expect(link("codex:a/../b?x=1", .codex) == nil, "an odd id makes no link")
        expect(link("claude:local_a&org=1", .claude) == nil, "nothing is added to the link")
    }

    run("plain chats: news while answered and unread, recent after") {
        func claude(updated: TimeInterval, settled: TimeInterval?, read: TimeInterval?) -> ChatItem.State {
            ClaudeChatList.item(.init(id: "a", title: "A", summary: nil, project: nil, updated: now.addingTimeInterval(-updated),
                                      settled: settled.map { now.addingTimeInterval(-$0) }, read: read.map { now.addingTimeInterval(-$0) }), now: now).state
        }
        expect(claude(updated: 10, settled: 600, read: 600) == .working, "you wrote after the last answer")
        expect(claude(updated: 3600, settled: 7200, read: 7200) == .recent, "an answer that never came")
        expect(claude(updated: 60, settled: 60, read: 900) == .done, "an answer you haven't read")
        expect(claude(updated: 60, settled: 60, read: 58) == .recent, "read")
        expect(claude(updated: 86400, settled: 86400, read: nil) == .recent, "too old for news")
        func gpt(_ ago: TimeInterval, _ status: Int?) -> ChatItem.State {
            ChatGPTChats.item(.init(id: "a", title: nil, updated: now.addingTimeInterval(-ago), status: status), now: now).state
        }
        expect(gpt(10, 3) == .working && gpt(600, nil) == .done && gpt(7200, nil) == .recent, "ChatGPT by status and age")
        expect(gpt(7200, 4) == .done && gpt(86400, 4) == .recent, "ChatGPT unread")
    }

    run("Recent holds the newest three, news all stay") {
        let list = (0..<6).map { i in
            ChatItem(id: "\(i)", kind: .claude, title: "", place: "", state: i == 5 ? .done : .recent, detail: "", since: now.addingTimeInterval(Double(-i) * 60))
        }
        expect(keepRecent(list.reversed()).map(\.id) == ["5", "0", "1", "2"], "\(keepRecent(list.reversed()).map(\.id))")
        let was = ["0": list[0]]
        var back = list[0]; back.state = .done
        expect(chatTurnEnds(previous: was, current: [back], now: now.addingTimeInterval(600)).isEmpty, "old news from Recent is no alert")
    }

    run("testClaudeWorking") {
        // A turn whose edge is your message (it started, not ended) is working.
        let c = ClaudeDesktopChats.parse(json(session(user: 60, edge: 60, activity: 5, status: nil)), now: now)
        expect(c?.state == .working && c?.place == "notch-ui" && c?.title == "Ebbrim chats", "\(String(describing: c))")
    }
    run("testClaudeWorkingTimesOut") {
        let c = ClaudeDesktopChats.parse(json(session(user: 3600, edge: 3600, activity: 3000, status: nil)), now: now)
        expect(c == nil, "stale working turn should drop: \(String(describing: c))")
    }
    run("testClaudeAsksWithQuestion") {
        let c = ClaudeDesktopChats.parse(json(session(status: "blocked", needs: "Push it as its own PR?\nYes or no")), now: now)
        expect(c?.state == .asks && c?.detail == "Push it as its own PR? Yes or no", "\(String(describing: c))")
    }
    run("testClaudeDoneThenSeen") {
        let done = ClaudeDesktopChats.parse(json(session(focus: 400)), now: now)
        expect(done?.state == .done && done?.detail == "Fixed the onboarding", "\(String(describing: done))")
        let seen = ClaudeDesktopChats.parse(json(session(focus: 100)), now: now)
        expect(seen?.state == .seen, "\(String(describing: seen))")
    }
    run("testClaudeOldSummaryIsIgnored") {
        // A summary written for an earlier turn says nothing about this one.
        let c = ClaudeDesktopChats.parse(json(session(status: "blocked", needs: "Old question", summaryCurrent: false)), now: now)
        expect(c?.state == .done && c?.detail == "Long report", "\(String(describing: c))")
    }
    run("testClaudeArchivedAndOld") {
        expect(ClaudeDesktopChats.parse(json(session(archived: true)), now: now) == nil, "archived")
        expect(ClaudeDesktopChats.parse(json(session(user: 100_000, edge: 90_000)), now: now) == nil, "older than a day")
    }

    let titles = CodexChats.titles(Data("""
    {"id":"t1","thread_name":"Old name","updated_at":"x"}
    {"id":"t1","thread_name":"Розкажи про цей проєкт","updated_at":"y"}
    """.utf8))
    func rollout(_ events: [String]) -> Data {
        Data(([#"{"type":"session_meta","payload":{"id":"t1","cwd":"/Users/x/weather app"}}"#] + events).joined(separator: "\n").utf8)
    }
    let started = #"{"type":"event_msg","payload":{"type":"task_started","started_at":"\#(Int(now.timeIntervalSince1970) - 90)"}}"#
    let complete = #"{"type":"event_msg","payload":{"type":"task_complete","completed_at":"\#(Int(now.timeIntervalSince1970) - 30)","last_agent_message":"Це **невеликий застосунок**.\nДалі"}}"#
    run("testCodexTitles") { expect(titles["t1"] == "Розкажи про цей проєкт", "\(titles)") }
    run("testCodexWorking") {
        let c = CodexChats.parse(rollout([started]), titles: titles, modified: now.addingTimeInterval(-10), now: now)
        expect(c?.state == .working && c?.kind == .codex && c?.place == "weather app", "\(String(describing: c))")
    }
    run("testCodexDone") {
        let c = CodexChats.parse(rollout([started, complete]), titles: titles, modified: now.addingTimeInterval(-30), now: now)
        expect(c?.state == .done && c?.detail == "Це невеликий застосунок." && c?.title == "Розкажи про цей проєкт", "\(String(describing: c))")
        let later = CodexChats.parse(rollout([started, complete]), titles: titles, modified: now, now: now.addingTimeInterval(7200))
        expect(later == nil, "done Codex chats drop after an hour")
    }

    run("testSortAndTurnEnds") {
        let w = ChatItem(id: "a", kind: .claude, title: "A", place: "", state: .working, detail: "", since: now.addingTimeInterval(-60))
        let d = ChatItem(id: "a", kind: .claude, title: "A", place: "", state: .done, detail: "", since: now)
        let q = ChatItem(id: "b", kind: .codex, title: "B", place: "", state: .asks, detail: "", since: now.addingTimeInterval(-500))
        expect(sortChats([w, q]).map(\.id) == ["b", "a"], "asks first")
        expect(chatTurnEnds(previous: nil, current: [d], now: now).isEmpty, "first reading is the baseline")
        expect(chatTurnEnds(previous: ["a": w], current: [d], now: now).map(\.id) == ["a"], "working → done")
        expect(chatTurnEnds(previous: ["a": d], current: [d], now: now).isEmpty, "no repeat")
        expect(chatTurnEnds(previous: [:], current: [q], now: now).isEmpty, "a new but old finish stays quiet")
    }
}
