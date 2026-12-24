import Foundation

private let now = utc("2026-12-01T12:00:00Z")
private func live(_ status: String, host: String? = nil, ago: TimeInterval = 60, kind: String = "interactive") -> LiveSession? {
    var d: [String: Any] = ["pid": 42, "sessionId": "s1", "cwd": "/Users/x/shop", "name": "Fix the tests",
                            "kind": kind, "status": status, "statusUpdatedAt": (now.timeIntervalSince1970 - ago) * 1000]
    if let host { d["hostSessionId"] = host }
    return LiveSession.parse(try! JSONSerialization.data(withJSONObject: d))
}
private let result = #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"ok"}]}}"#

func chatLiveTests() {
    run("testLiveSessionStates") {
        let busy = live("busy")?.item(finished: false, now: now)
        expect(busy?.state == .working && busy?.terminal == 42 && busy?.title == "Fix the tests" && busy?.place == "shop", "\(String(describing: busy))")
        expect(live("idle")?.item(finished: false, now: now).state == .seen, "idle at launch is just open")
        expect(live("idle")?.item(finished: true, now: now).state == .done, "its turn ended while we watched")
        expect(live("idle", ago: 3600)?.item(finished: true, now: now).state == .seen, "old news")
        expect(live("busy", kind: "background") == nil, "only chats")
    }
    run("testMergeLive") {
        func chat(_ id: String, _ s: ChatItem.State) -> ChatItem {
            ChatItem(id: "claude:" + id, kind: .claude, title: id, place: "", state: s, detail: "", since: now)
        }
        let desk = [chat("local_a", .seen), chat("local_b", .seen), chat("local_c", .done)]
        let sessions = [live("idle", host: "local_a")!, live("busy")!]
        let m = mergeLive(desk, live: sessions, listed: ["local_a", "local_b", "local_c"], terminals: true, finished: [], now: now)
        expect(m.map(\.id) == ["claude:local_a", "claude:local_c", "claude:s1"], "closed and seen drops: \(m.map(\.id))")
        let off = mergeLive(desk, live: sessions, listed: ["local_a", "local_b", "local_c"], terminals: false, finished: [], now: now)
        expect(!off.contains { $0.terminal != nil }, "terminal chats off")
        let old = mergeLive([], live: [live("idle", host: "local_z")!], listed: [], terminals: true, finished: [], now: now)
        expect(old.map(\.id) == ["claude:local_z"] && old.first?.terminal == nil, "open, though its record is old")
        expect(mergeLive(desk, live: [], listed: [], terminals: true, finished: [], now: now).count == 3, "no session files: keep recent")
    }
    run("testArchivedIsToldFromOld") {
        func file(_ archived: Bool) -> Data { Data(#"{"sessionId":"local_q","isArchived":\#(archived),"lastTurnEdgeAt":1000,"latestUserFrameAt":500}"#.utf8) }
        expect(ClaudeDesktopChats.parse(file(false), now: now) == nil && !ClaudeDesktopChats.isArchived(file(false)), "old, not archived: may still be open")
        expect(ClaudeDesktopChats.isArchived(file(true)), "archived stays out")
    }
    run("testTerminalAppPath") {
        expect(TerminalApp.appPath("/Applications/Rex.app/Contents/MacOS/Rex") == "/Applications/Rex.app", "an app's own program")
        expect(TerminalApp.appPath("/x/Rex Server.app/Contents/MacOS/rex") == "/x/Rex Server.app", "a helper")
        expect(TerminalApp.appPath("/bin/zsh") == nil && TerminalApp.of(1) == nil, "no app")
    }
    run("testAgentsOfAChat") {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ebbrim-agents-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("proj/s1/subagents")
        try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try! Data("{}".utf8).write(to: root.appendingPathComponent("proj/s1.jsonl"))
        func agent(_ id: String, _ body: String, age: TimeInterval = 0) {
            let f = dir.appendingPathComponent("agent-\(id).jsonl")
            try! Data(body.utf8).write(to: f)
            try! Data(#"{"description":"Task \#(id)"}"#.utf8).write(to: dir.appendingPathComponent("agent-\(id).meta.json"))
            try! fm.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: f.path)
        }
        // A chat that moved to another worktree leaves its old transcript behind.
        let moved = root.appendingPathComponent("a-old")
        try! fm.createDirectory(at: moved, withIntermediateDirectories: true)
        let stale = moved.appendingPathComponent("s1.jsonl")
        try! Data("{}".utf8).write(to: stale)
        try! fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: stale.path)
        agent("run", result)
        agent("old", result, age: 600)
        agent("end", #"{"type":"assistant","message":{"stop_reason":"end_turn","content":[]}}"#)
        let t = ChatActivity.transcript("s1", in: root)
        expect(t?.deletingLastPathComponent().lastPathComponent == "proj", "the newest one: \(String(describing: t))")
        let a = t.map { ChatActivity.agents(of: $0, now: Date()) } ?? []
        expect(a.map(\.task) == ["Task run"], "\(a)")
    }
}
