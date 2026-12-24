import SwiftUI
import AppKit

/// `EBBRIM_SNAPSHOT=<folder> Ebbrim.app/Contents/MacOS/Ebbrim` draws the chat
/// views and Settings with sample data to PNGs in <folder>, then quits before
/// anything else runs (it never touches a running Ebbrim or its data). For
/// checking the views without a screen recording permission.
@MainActor
enum Snapshots {
    static func runIfAsked(feed: UsageFeed) {
        if ProcessInfo.processInfo.environment["EBBRIM_SCROLLCHECK"] != nil { scrollCheck(feed: feed) }
        if ProcessInfo.processInfo.environment["EBBRIM_SETTINGSCHECK"] != nil { settingsCheck() }
        if ProcessInfo.processInfo.environment["EBBRIM_COST"] != nil { cost() }
        if ProcessInfo.processInfo.environment["EBBRIM_LEAVECHECK"] != nil { leaving() }
        if let dir = ProcessInfo.processInfo.environment["EBBRIM_FILM"] { film(URL(fileURLWithPath: dir, isDirectory: true)) }
        guard let dir = ProcessInfo.processInfo.environment["EBBRIM_SNAPSHOT"] else { return }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let now = Date()
        let chats = ChatStore.sample(now: now)
        let working = chats.filter { $0.state == .working }

        func card<V: View>(_ v: V) -> some View {
            v.background(Color.black.opacity(0.9), in: RoundedRectangle(cornerRadius: CardMetrics.radius, style: .continuous))
                .padding(20).background(Color(white: 0.3))
        }
        func chatCard(_ c: [ChatItem], _ h: CGFloat, _ name: String) {
            saveWindow(card(ChatsTooltipView(chats: c, onOpen: { _ in }).environment(\.cardShown, true))
                .frame(width: 340, height: h, alignment: .top).background(Color(white: 0.3)),
                       CGSize(width: 340, height: h), name, out)
        }
        chatCard(chats, 480, "chats-card")
        chatCard(working, 340, "chats-card-working")
        chatCard([], 160, "chats-card-empty")
        chatCard(chats.filter { $0.state == .recent || $0.state == .seen }, 300, "chats-card-recent")
        save(HStack(spacing: 16) {
            FloatingIsland(chat: chats[0], alert: nil)
            FloatingIsland(chat: nil, alert: .init(kind: .claude, severity: .risk, left: 22,
                                                   runsOutAt: now.addingTimeInterval(4200), resetsAt: now.addingTimeInterval(9000)))
        }.padding(20).background(Color(white: 0.6)), "island-bottom", out)
        save(HStack(spacing: 16) {
            ForEach(Array([ChatSummary(), ChatSummary(working), ChatSummary(chats.filter { $0.state == .done }), ChatSummary(chats)].enumerated()), id: \.offset) { _, s in
                ChatsChipFace(summary: s).frame(width: NotchLayout.contentW + 6).padding(8).background(.black)
            }
            ChatsChipFace(summary: ChatSummary(chats), horizontal: true).padding(8).background(.black)
        }.padding(20).background(Color(white: 0.3)), "chats-chips", out)
        save(HStack(spacing: 16) {
            ChatIslandInfo(chat: chats[0], onWidth: { _ in }).padding(10).background(.black)
            ChatIslandInfo(chat: chats[1], onWidth: { _ in }).padding(10).background(.black)
        }.padding(20).background(Color(white: 0.3)), "chats-island", out)
        // The usage card: Max 20x (the week is the session) and a plan with both
        // windows, with the reset near and far.
        func usage(_ plan: String, session: Bool, weekIn days: Double) -> ProviderUsage {
            let week = LimitWindow(id: "w", span: .weekly, usedPercent: 2, resetsAt: now.addingTimeInterval(days * 86400 + 60))
            let five = LimitWindow(id: "s", span: .session, usedPercent: 46, resetsAt: now.addingTimeInterval(2 * 3600 + 900))
            return ProviderUsage(kind: .claude, name: "Claude", windows: session ? [five, week] : [week], capturedAt: now,
                                 freshness: .live, sourceLabel: "Claude Desktop", plan: plan)
        }
        save(HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                card(ProviderPanel(provider: usage("Max 20x", session: false, weekIn: 1.35)))
                card(ProviderPanel(provider: usage("Max 20x", session: false, weekIn: 5)))
            }
            VStack(spacing: 0) {
                card(ProviderPanel(provider: usage("Max 5x", session: true, weekIn: 1.35)))
                card(ProviderPanel(provider: usage("Max 5x", session: true, weekIn: 5)))
            }
        }, "usage-resets", out)
        let model = NotchModel(), store = ChatStore(), limits = ActivityTracker(feed: feed, keeps: false)
        for p in SettingsView.Pane.allCases {
            saveWindow(SettingsView(feed: feed, model: model, chats: store, alerts: limits, onEdge: { _ in }, onRefresh: {}, startPane: p),
                       SettingsView.size, "settings-" + p.rawValue, out)
        }
        // The whole notch on the bottom edge: out, tucked, out by itself for a chat.
        model.keeps = false
        let notch = NotchModel()
        notch.keeps = false; notch.edge = .bottom; notch.centerFrac = 0.5
        let sampleChats = ChatStore(sample: chats)
        let mock = UsageFeed.mock()
        let whole = Embedded { NotchView(feed: mock, activity: ActivityTracker(feed: mock), servers: ServerStore(), chats: sampleChats, model: notch,
                                         onOpen: { _ in }, onKill: { _ in }, onOpenChat: { _ in }) }.background(Color(white: 0.62))
        let area = CGSize(width: 520, height: 130)
        saveWindow(whole, area, "notch-out", out)
        notch.autoHide = true
        saveWindow(whole, area, "notch-tucked", out)
        sampleChats.play = { _ in }
        sampleChats.test()
        saveWindow(whole, area, "notch-island", out)
        // `EBBRIM_LIVE=1`: the chats card with this Mac's own chats.
        if ProcessInfo.processInfo.environment["EBBRIM_LIVE"] != nil {
            let mine = ChatStore()
            mine.start()
            RunLoop.main.run(until: Date().addingTimeInterval(2))
            mine.stop()
            for c in mine.chats { print(c.state, c.app ?? (c.terminal == nil ? "-" : "terminal"), c.agents.count, c.title) }
            chatCard(mine.chats, 480, "live-chats")
        }
        model.autoHide = true
        saveWindow(SettingsView(feed: feed, model: model, chats: store, alerts: limits, onEdge: { _ in }, onRefresh: {}, startPane: .appearance),
                   CGSize(width: 780, height: 560), "settings-appearance-tucked", out)
        exit(0)
    }

    /// `EBBRIM_FILM=<folder>`: what still pictures can't show. Plays the notch in
    /// a window under every other one, on the desktop, and photographs that
    /// window (an app may always photograph its own): the drop at rest, coming
    /// out, going back, and the card over a busy background. With
    /// `EBBRIM_FILM_ASKS=1` a chat waits for you, on a dark background.
    private static func film(_ out: URL) {
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        typealias Shoot = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { print("FAIL no capture"); exit(1) }
        let shoot = unsafeBitCast(f, to: Shoot.self)
        let size = CGSize(width: 420, height: 420)
        let home = NSScreen.screens[0].frame
        let frame = NSRect(x: home.midX - size.width / 2, y: home.midY - size.height / 2, width: size.width, height: size.height)
        func window<V: View>(_ v: V) -> NSWindow { place(NSHostingView(rootView: v)) }
        func place(_ v: NSView) -> NSWindow {
            let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: .darkAqua)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
            w.contentView = v
            w.setFrame(frame, display: true)
            w.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            w.ignoresMouseEvents = true
            w.orderFrontRegardless()
            return w
        }
        func wait(_ t: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        let asks = ProcessInfo.processInfo.environment["EBBRIM_FILM_ASKS"] != nil
        let busy = window(VStack(alignment: .leading, spacing: 2) {
            ForEach(0..<26, id: \.self) { i in
                Text("Text behind the card \(i) — quick brown fox jumps over").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(i % 3 == 0 ? .blue : asks ? Color(white: 0.4) : .black)
            }
        }.frame(width: size.width, height: size.height).background(asks ? Color(white: 0.11) : .white))
        // Every state of the tucked-away curve on light and dark. Only a real
        // window shows its blur.
        let states = window(HStack(spacing: 24) {
            ForEach([Color(white: 0.85), Color(white: 0.12)], id: \.self) { bg in
                VStack(spacing: 14) {
                    ForEach(CurveState.allCases, id: \.self) { s in
                        EdgeCurve(edge: .bottom, state: s).frame(width: 130, height: 26, alignment: .bottom).background(bg)
                    }
                }
                ForEach([Edge.left, .right], id: \.self) { e in
                    EdgeCurve(edge: e, state: .yourTurn).frame(width: 40, height: 130, alignment: e == .left ? .leading : .trailing).background(bg)
                }
            }
        }.frame(width: 620, height: 260).background(Color(white: 0.5)))
        states.setContentSize(CGSize(width: 620, height: 260)); wait(0.6)
        func picture(_ w: NSWindow) -> CGImage? {
            var one = [UnsafeRawPointer(bitPattern: UInt(w.windowNumber))]
            return shoot(.null, CFArrayCreate(nil, &one, 1, nil)!, 0)?.takeRetainedValue()
        }
        func keep(_ c: CGImage?, _ name: String) {
            guard let c else { print("FAIL \(name): no picture"); return }
            try? NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
        }
        keep(picture(states), "curve")
        // How each light moves: one row a state, one column every 0.2 s.
        let moves = window(VStack(spacing: 10) {
            ForEach(CurveState.allCases, id: \.self) { EdgeCurve(edge: .bottom, state: $0) }
        }.padding(8).background(Color(white: 0.3)))
        moves.setContentSize(CGSize(width: 106, height: 142)); wait(0.6)
        var frames: [CGImage] = []
        let from = Date()
        for i in 0..<16 { wait(max(0.001, from.addingTimeInterval(Double(i) * 0.2).timeIntervalSinceNow)); picture(moves).map { frames.append($0) } }
        moves.orderOut(nil)
        if let f = frames.first, let ctx = CGContext(data: nil, width: f.width * frames.count, height: f.height, bitsPerComponent: 8, bytesPerRow: 0,
                                                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            for (i, c) in frames.enumerated() { ctx.draw(c, in: CGRect(x: i * f.width, y: 0, width: f.width, height: f.height)) }
            keep(ctx.makeImage(), "moves")
        }
        // The bench, once in each state.
        let bench = NotchModel()
        bench.keeps = false; bench.edge = .bottom; bench.autoHide = true
        let tune = window(TuneView(model: bench))
        tune.setContentSize(TuneView.size)
        for s in CurveState.allCases { CurveLooks.shared.shown = s; wait(0.7); keep(picture(tune), "tune-\(s)") }
        bench.edge = .right; wait(0.7); keep(picture(tune), "tune-side")
        bench.edge = .bottom
        for f in [0.3, 0.6, 0.9] { CurveLooks.shared.look.flat = f; wait(0.7); keep(picture(tune), "tune-flat-\(Int(f * 100))") }
        CurveLooks.shared.look = CurveLook()
        for (n, l) in [("even", CurveLook.Line(width: 1, bright: 0.5, fade: 0)), ("half", .init(width: 1, bright: 0.5, fade: 0.5)), ("full", .init(width: 2, bright: 0.8, fade: 1))] {
            CurveLooks.shared.look.line = l; wait(0.7); keep(picture(tune), "tune-line-\(n)")
        }
        bench.edge = .right; wait(0.7); keep(picture(tune), "tune-line-side")
        CurveLooks.shared.look = CurveLook()
        CurveLooks.shared.shown = nil
        tune.orderOut(nil)
        states.orderOut(nil)
        for edge in [Edge.right, .bottom] {
            let model = NotchModel()
            model.keeps = false; model.edge = edge; model.centerFrac = 0.5; model.autoHide = true
            let feed = UsageFeed.mock(), chats = ChatStore(sample: ChatStore.sample(now: Date()).filter { asks || ($0.state != .asks && $0.state != .done) })
            chats.play = { _ in }
            let w = place(NotchView(feed: feed, activity: ActivityTracker(feed: feed), servers: ServerStore(sample: []), chats: chats, model: model,
                                     onOpen: { _ in }, onKill: { _ in }, onOpenChat: { _ in }))
            var ids = [w, busy].map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
            let list = CFArrayCreate(nil, &ids, ids.count, nil)!
            let top = NSScreen.screens[0].frame.maxY
            let whole = CGRect(x: frame.minX, y: top - frame.maxY, width: size.width, height: size.height)
            func roll(_ name: String, _ part: CGRect, _ n: Int, every: TimeInterval, start: () -> Void = {}) {
                var shots: [(CGImage, TimeInterval)] = []
                let t0 = Date(); start()
                for i in 0..<n {
                    wait(max(0.001, t0.addingTimeInterval(Double(i) * every).timeIntervalSinceNow))
                    let t = Date().timeIntervalSince(t0)
                    if let c = shoot(part.offsetBy(dx: whole.minX, dy: whole.minY), list, 0)?.takeRetainedValue() { shots.append((c, t)) }
                }
                guard let first = shots.first?.0 else { print("FAIL \(name): no picture"); return }
                let g = 6, wide = (first.width + g) * shots.count
                guard let ctx = CGContext(data: nil, width: wide, height: first.height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                for (i, s) in shots.enumerated() { ctx.draw(s.0, in: CGRect(x: i * (first.width + g), y: 0, width: first.width, height: first.height)) }
                let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name)-\(edge.rawValue).png"))
                print(name, edge.rawValue, first.width, first.height, shots.map { String(format: "%.0f", $0.1 * 1000) }.joined(separator: " "))
            }
            let rest = edge == .right ? CGRect(x: 380, y: 160, width: 40, height: 100) : CGRect(x: 160, y: 390, width: 100, height: 30)
            let pill = edge == .right ? CGRect(x: 350, y: 60, width: 70, height: 310) : CGRect(x: 30, y: 370, width: 360, height: 50)
            wait(1)
            roll("rest", rest, 10, every: 0.6)
            roll("out", pill, 14, every: 0.05) { model.revealed = true }
            model.active = .chats       // the cursor on the chats, then gone
            wait(0.8)
            roll("back", pill, 14, every: 0.045) { model.active = .none; model.revealed = false }
            wait(0.5)
            roll("island", CGRect(x: 0, y: 60, width: 420, height: 360), 5, every: 0.22) { chats.test() }
            model.revealed = true; model.active = .chats
            wait(1)
            roll("card", CGRect(origin: .zero, size: size), 1, every: 1)
            w.orderOut(nil)
        }
        exit(0)
    }

    /// `EBBRIM_MOCK=1 EBBRIM_LEAVECHECK=1`: how the notch goes away, read from
    /// pictures of its window: right after a drag, step by step, and caught halfway.
    private static func leaving() {
        typealias Shoot = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { print("FAIL no capture"); exit(1) }
        let shoot = unsafeBitCast(f, to: Shoot.self)
        let home = NSScreen.screens[0].frame
        let frame = NSRect(x: home.midX - 210, y: home.midY - 210, width: 420, height: 420)
        func place(_ v: NSView) -> NSWindow {
            let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: .darkAqua)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.ignoresMouseEvents = true
            w.contentView = v
            w.setFrame(frame, display: true)
            w.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            w.orderFrontRegardless()
            return w
        }
        func wait(_ t: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        func picture(_ w: NSWindow) -> CGImage? {
            var one = [UnsafeRawPointer(bitPattern: UInt(w.windowNumber))]
            return shoot(.null, CFArrayCreate(nil, &one, 1, nil)!, 0)?.takeRetainedValue()
        }
        // Dragged from the bottom to the right edge, then the cursor leaves soon after.
        let moved = NotchModel()
        moved.keeps = false; moved.edge = .bottom; moved.autoHide = true; moved.revealed = true
        let still = UsageFeed.mock()
        let d = place(NotchView(feed: still, activity: ActivityTracker(feed: still, keeps: false), servers: ServerStore(sample: []), chats: ChatStore(sample: []), model: moved,
                                 onOpen: { _ in }, onKill: { _ in }, onOpenChat: { _ in }))
        wait(1)
        moved.dragEdge = .bottom; moved.dragCenter = CGPoint(x: 210, y: 380); moved.dragging = true; wait(0.2)
        moved.dragEdge = .right; moved.dragCenter = CGPoint(x: 380, y: 210); wait(0.3)
        moved.edge = .right; moved.dragging = false; wait(0.7)
        moved.revealed = false; moved.active = .none
        var tall: [Int] = []
        for _ in 0..<16 {
            wait(0.05)
            guard let c = picture(d) else { continue }
            // Rows with something black at the right rim.
            let rep = NSBitmapImageRep(cgImage: c)
            tall.append((0..<c.height).filter { (rep.colorAt(x: c.width - 2, y: $0)?.alphaComponent ?? 0) > 0.5 }.count / 2)
        }
        print("after a drag, black along the edge every 50 ms:", tall)
        print(tall.count > 12 && tall[10] < 100 ? "docked: ok" : "FAIL docked: the notch stays out")
        // Going away it only fades, it never narrows on the way: how far the black reaches in, and how long
        // it is right at the edge, frame by frame. Then caught halfway.
        func black() -> (deep: Int, long: Int) {
            // Now and then a picture comes out empty; the notch never is.
            var shot = picture(d)
            for _ in 0..<5 where shot.map({ (NSBitmapImageRep(cgImage: $0).colorAt(x: $0.width - 1, y: $0.height / 2)?.alphaComponent ?? 0) < 0.5 }) ?? true { shot = picture(d) }
            guard let c = shot else { return (0, 0) }
            let rep = NSBitmapImageRep(cgImage: c)
            func on(_ x: Int, _ y: Int) -> Bool { (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }
            return ((0..<80).filter { on(c.width - 1 - $0, c.height / 2) }.count / 2, (0..<c.height).filter { on(c.width - 2, $0) }.count / 2)
        }
        moved.revealed = true
        var came: [(deep: Int, long: Int)] = []
        for _ in 0..<24 { wait(0.05); came.append(black()) }
        let out = came.last!
        print("coming out:", came.map { "\($0.deep)×\($0.long)" }.joined(separator: " "))
        moved.revealed = false
        var way: [(deep: Int, long: Int)] = []
        for _ in 0..<14 { wait(0.02); way.append(black()) }
        wait(0.5); let tucked = black()
        print("going away, reach × length:", way.map { "\($0.deep)×\($0.long)" }.joined(separator: " "), "| out \(out) tucked \(tucked)")
        let odd = way.filter { $0.deep > tucked.deep + 1 && $0.long < out.long * 3 / 4 }
        print(odd.isEmpty && tucked.long < 100 && way.allSatisfy { $0.deep >= tucked.deep - 1 } ? "leave: ok" : "FAIL leave: \(odd)")
        moved.revealed = true; wait(1.2)
        // After a long wait the first picture of a covered window can be an old
        // one, so it is taken twice.
        let old = black(); wait(0.03); let now = black()
        print("after a long wait:", old, "30 ms later:", now)
        moved.revealed = false; wait(0.1)
        let half = black()
        moved.revealed = true
        var back: [(deep: Int, long: Int)] = []
        for _ in 0..<12 { wait(0.03); back.append(black()) }
        let again = back.last!
        print("caught at", half, "then", back.map { "\($0.deep)×\($0.long)" }.joined(separator: " "))
        print(abs(again.deep - out.deep) <= 1 && abs(again.long - out.long) <= 3 ? "caught: ok" : "FAIL caught: \(again), not \(out)")
        d.orderOut(nil)
        exit(0)
    }

    /// `EBBRIM_MOCK=1 EBBRIM_COST=1`: opens and closes the notch and its chats
    /// card eight times, 26 chats in it, and prints what one round costs this
    /// process and its longest frame. `EBBRIM_COST=notch` leaves the card out.
    private static func cost() {
        let model = NotchModel(), feed = UsageFeed.mock()
        model.keeps = false; model.edge = .bottom; model.autoHide = true
        let bare = ProcessInfo.processInfo.environment["EBBRIM_COST"] == "notch"      // without the card
        let some = ChatStore.sample(now: Date())
        let chats = ChatStore(sample: (0..<26).map { i in
            let c = some[i % some.count]
            return ChatItem(id: "c\(i)", kind: c.kind, title: c.title, place: c.place, state: c.state, detail: c.detail, since: c.since, agents: c.agents)
        })
        let f = NSScreen.screens[0].frame
        let w = NSWindow(contentRect: f, styleMask: .borderless, backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: .darkAqua)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.ignoresMouseEvents = true
        w.contentView = NotchView(feed: feed, activity: ActivityTracker(feed: feed, keeps: false), servers: ServerStore(sample: []), chats: chats,
                                                          model: model, onOpen: { _ in }, onKill: { _ in }, onOpenChat: { _ in })
        w.setFrame(f, display: true)
        w.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        w.orderFrontRegardless()
        func cpu() -> Double {
            var r = rusage(); getrusage(RUSAGE_SELF, &r)
            return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) * 1000 + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1000
        }
        var last = CACurrentMediaTime(), gap = 0.0
        /// Turns the main loop in 2 ms steps: a longer step is a busy main thread.
        func run(_ t: TimeInterval) {
            let end = CACurrentMediaTime() + t
            last = CACurrentMediaTime()
            while CACurrentMediaTime() < end {
                RunLoop.main.run(until: Date().addingTimeInterval(0.002))
                let now = CACurrentMediaTime(); gap = max(gap, now - last); last = now
            }
        }
        run(1.5)
        let idle = cpu(); run(2); let rest = (cpu() - idle) / 2
        var open = 0.0, close = 0.0; gap = 0
        var gaps = (0.0, 0.0)
        for _ in 0..<8 {
            gap = 0; var a = cpu()
            model.revealed = true; run(0.3)
            if !bare { model.active = .chats }
            run(0.7); open += cpu() - a - rest
            gaps.0 = max(gaps.0, gap); gap = 0; a = cpu()
            model.active = .none; model.revealed = false; run(1); close += cpu() - a - rest
            gaps.1 = max(gaps.1, gap)
        }
        print(String(format: "resting %.0f ms/s; opening %.0f ms, longest step %.0f ms; closing %.0f ms, longest step %.0f ms",
                     rest, open / 8, gaps.0 * 1000, close / 8, gaps.1 * 1000))
        exit(0)
    }

    /// `EBBRIM_MOCK=1 EBBRIM_SETTINGSCHECK=1`: presses every control of Settings
    /// the way VoiceOver does and checks what it changed. Mock data only, so
    /// nothing reaches the user's own settings. With `EBBRIM_SNAPSHOT=<folder>`
    /// it saves each page in each state. Exits 0 when everything answered.
    private static func settingsCheck() {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard UsageFeed.isMock else { print("FAIL needs EBBRIM_MOCK=1"); exit(1) }
        let before = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") as NSDictionary?
        let out = ProcessInfo.processInfo.environment["EBBRIM_SNAPSHOT"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let out { try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }
        let feed = UsageFeed.mock(), model = NotchModel(), chats = ChatStore(sample: []), limits = ActivityTracker(feed: feed)
        chats.claudeOn = true; chats.terminalOn = true; chats.codexOn = true; chats.claudeChatsOn = true; chats.chatGPTOn = true; chats.detailsOn = true; chats.showChip = true
        chats.notifyAsks = true; chats.notifyDone = true; chats.islandSeconds = 5
        limits.alertsOn = true
        var said: [String] = [], failed = 0, passed = 0
        chats.play = { said.append("sound " + $0) }
        let size = CGSize(width: SettingsView.size.width, height: 1000)      // tall: every row is laid out
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: SettingsView(
            feed: feed, model: model, chats: chats, alerts: limits,
            onEdge: { model.edge = $0 }, onRefresh: { said.append("refresh") }, onWelcome: { said.append("welcome") },
            onAccess: { said.append("access") }, onQuit: { said.append("quit") }, onTune: { said.append("tune") }, scrolls: false))
        var root: NSView = host
        window.contentView = host
        // SwiftUI builds its accessibility tree only once somebody asks for it.
        for flag in ["AXEnhancedUserInterface", "AXManualAccessibility"] {
            let set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
            if NSApp.responds(to: set) { NSApp.perform(set, with: true as NSNumber, with: flag as NSString) }
        }
        func settle(_ t: TimeInterval = 0.12) { root.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        // SwiftUI's nodes answer the accessibility selectors without declaring the protocol.
        struct Node {
            let o: NSObject
            private func ask(_ s: String) -> Any? {
                o.responds(to: NSSelectorFromString(s)) ? o.perform(NSSelectorFromString(s))?.takeUnretainedValue() : nil
            }
            var label: String { ask("accessibilityLabel") as? String ?? "" }
            var value: String { ask("accessibilityValue").map { "\($0)" } ?? "" }
            var role: String { ask("accessibilityRole") as? String ?? "" }
            var children: [Node] { (ask("accessibilityChildren") as? [NSObject] ?? []).map(Node.init) }
            func press() {
                typealias Press = @convention(c) (NSObject, Selector) -> Bool
                let s = NSSelectorFromString("accessibilityPerformPress")
                guard o.responds(to: s) else { return }
                _ = unsafeBitCast(o.method(for: s), to: Press.self)(o, s)
            }
        }
        func all(_ n: Node) -> [Node] { [n] + n.children.flatMap(all) }
        func nodes() -> [Node] { all(Node(o: root)) }
        func find(_ label: String) -> Node? {
            nodes().first { $0.label == label && ["AXButton", "AXCheckBox", "AXSwitch"].contains($0.role) }
        }
        func check(_ what: String, _ ok: Bool) { if ok { passed += 1 } else { failed += 1; print("FAIL", what) } }
        func press(_ label: String, _ what: String, _ ok: () -> Bool) {
            guard let e = find(label) else { check("\(label): not there", false); return }
            e.press(); settle()
            check("\(label): \(what)", ok())
        }
        func flips(_ label: String, _ value: () -> Bool) {
            let was = value()
            press(label, "did not turn \(was ? "off" : "on")") { value() == !was }
            press(label, "did not turn back") { value() == was }
        }
        func shot(_ name: String) {
            guard let out, let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
            settle(0.35)
            root.cacheDisplay(in: root.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
        }
        func open(_ pane: String) { press(pane, "page did not open") { nodes().filter { $0.label == pane || $0.value == pane }.count > 1 } }
        func says(_ word: String) -> Bool { said.last == word }
        func text(_ t: String) -> Bool { nodes().contains { $0.label.contains(t) || $0.value.contains(t) } }
        settle(0.4)
        if ProcessInfo.processInfo.environment["EBBRIM_SETTINGSCHECK"] == "list" {
            for n in nodes() { print(n.role, "|", n.label, "|", n.value) }
        }

        open("Accounts"); shot("1-accounts")
        press("Refresh", "asked for nothing") { says("refresh") }
        settle(1.3)
        check("Refresh is offered again", find("Refresh") != nil)
        model.names[.claude] = "Work"; settle(); check("a renamed account shows its name", text("Work")); shot("1-accounts-renamed"); model.names = [:]
        press("Disconnect Codex", "still connected") { !feed.settings.codexEnabled }
        shot("1-accounts-one-off")
        open("Appearance")
        check("a disconnected account says so", text("Not connected") && find("Show Codex") == nil); shot("4-appearance-one-off")
        open("Accounts")
        press("Connect", "did not connect Codex again") { feed.settings.codexEnabled }
        press("Disconnect Claude", "still connected") { !feed.settings.claudeEnabled }
        press("Disconnect Codex", "still connected") { !feed.settings.codexEnabled }
        check("nothing connected: says so, offers no refresh", text("Nothing is connected") && find("Refresh") == nil); shot("1-accounts-none")
        feed.perform(.setClaude(true)); feed.perform(.setCodex(true)); settle()

        open("Chats"); shot("2-chats")
        flips("Claude Code in Claude Desktop") { chats.claudeOn }
        flips("Claude chats") { chats.claudeChatsOn }
        flips("ChatGPT") { chats.chatGPTOn }
        flips("Claude Code in a terminal") { chats.terminalOn }
        flips("Codex") { chats.codexOn }
        flips("Count a chat's agents") { chats.detailsOn }
        check("nothing about looks on the Chats page", !text("In the notch"))

        open("Notifications"); shot("3-notifications")
        flips("When a chat needs you") { chats.notifyAsks }
        flips("When a chat finishes") { chats.notifyDone }
        flips("When a limit runs low") { limits.alertsOn }
        press("3 s", "time not set") { chats.islandSeconds == 3 }
        press("10 s", "time not set") { chats.islandSeconds == 10 }
        chats.soundDone = "Glass"; settle()
        press("Play the sound when a chat finishes", "no sound") { says("sound Glass") }
        press("Send a test", "no alert") { chats.notice != nil }
        chats.notifyAsks = false; chats.notifyDone = false; limits.alertsOn = false; settle(0.4)
        check("alerts off: their sounds are put away", find("Play the sound when a chat finishes") == nil && find("3 s") == nil)
        shot("3-notifications-off")

        open("Appearance"); model.autoHide = false; settle(); shot("4-appearance")
        func tile(_ word: String) -> String { nodes().map(\.label).first { $0.hasPrefix(word) } ?? word }
        func steps() -> Bool { NotchLayout.items(feed.providers, hovering: false) != NotchLayout.items(feed.providers, hovering: true) }
        check("always visible: the gear comes with the cursor", steps())
        press(tile("Tucked away"), "not tucked") { model.autoHide }
        check("tucked away: the notch comes and goes whole", !steps())
        shot("4-appearance-tucked")
        press("Fine-tune…", "no bench") { says("tune") }
        press(tile("Always visible"), "still tucked") { !model.autoHide }
        press("Left", "not there") { model.edge == .left }
        press("Bottom", "not there") { model.edge == .bottom }
        press("Right", "not there") { model.edge == .right }
        flips("Show Claude") { !model.hiddenKinds.contains(.claude) }
        flips("Show Codex") { !model.hiddenKinds.contains(.codex) }
        flips("Show Chats") { chats.showChip }
        flips("Show Local servers") { feed.settings.serversEnabled }
        let order = model.order
        model.move(order[1], to: order[0]); check("the second row moves up", model.order == [order[1], order[0]])
        model.move(order[1], to: order[0]); check("the first row moves down", model.order == order)

        open("General"); shot("5-general")
        flips("Open at Login") { feed.settings.launchAtLogin }
        press("Show", "no panel") { says("access") }
        press("Open", "no tour") { says("welcome") }
        press("Quit", "no quit") { says("quit") }
        check("Uninstall is offered", find("Uninstall…") != nil)

        // The bench for the tucked-away notch.
        let looks = CurveLooks.shared
        looks.look = CurveLook(); looks.shown = .working
        let bench = NSHostingView(rootView: TuneView(model: model, copy: { said.append($0) }, scrolls: false))
        window.contentView = bench; root = bench; settle(0.4)
        for s in CurveState.allCases {
            press(TuneView.name(s), "state not shown") { looks.shown == s }
            let named = nodes().filter { $0.role == "AXSlider" }.map(\.label)
            check("\(TuneView.name(s)): its sliders are there \(named)", named.contains("Brightness") && named.count == [.quiet: 10, .yourTurn: 13][s, default: 12])
        }
        press("Waiting", "state not shown") { looks.shown == .yourTurn }
        press("There and back", "light doesn't return") { looks.look.returns }
        press("One way", "light returns") { !looks.look.returns }
        press("Light", "backdrop") { find("Dark") != nil }
        looks.look.depth = 9; looks.look.length = 100; settle()
        check("a new size reaches the shape and the hover zone", Drop.rest.depth == 9 && Drop.rest.length == 100)
        // The top: round, then flat over half of the length.
        func top(_ flat: Double) -> CGFloat {
            looks.look.flat = flat
            let b = Path(Drop.atRest(.bottom, in: CGSize(width: 100, height: 24)))
            return CGFloat((0..<100).filter { b.contains(CGPoint(x: CGFloat($0) + 0.5, y: 24 - 8.8)) }.count)
        }
        let roundTop = top(0), flatTop = top(0.5)
        check("the flat top widens the shape up there: \(roundTop) → \(flatTop)", roundTop < 15 && flatTop > 50 && flatTop < 65)
        let rim = Path(Drop.rim(.bottom, in: CGSize(width: 100, height: 24)))
        check("the line leaves out the screen edge", !rim.strokedPath(StrokeStyle(lineWidth: 1)).contains(CGPoint(x: 50, y: 24)) && abs(rim.boundingRect.height - looks.look.depth) < 0.1)
        check("a look saved before the line gets the standard one", CurveLook.from(Data(#"{"depth":9}"#.utf8))?.line == CurveLook().line)
        check("a look saved before the flat top still counts", CurveLook.from(Data(#"{"depth":9}"#.utf8))?.depth == 9)
        // Docked a moment ago: a trace of the drag must not keep the notch out.
        var docked = PillShape(notch: NotchShape(radius: 11, panel: IslandPanel(rect: .zero, radius: 12), progress: 0, detach: 0.001), drop: 0)
        check("a notch just dragged still tucks away", docked.path(in: CGRect(x: 0, y: 0, width: 30, height: 300)).boundingRect.height < 110)
        docked.drop = 1
        check("and comes out whole", docked.path(in: CGRect(x: 0, y: 0, width: 30, height: 300)).boundingRect.height >= 300)
        press("Copy values", "nothing copied") {
            (said.last?.data(using: .utf8)).flatMap { try? JSONDecoder().decode(CurveLook.self, from: $0) } == looks.look
        }
        press("Reset", "not reset") { looks.look == CurveLook() }
        press("Undo reset", "not brought back") { looks.look.depth == 9 }
        looks.look = CurveLook(); looks.shown = nil
        // What the light says.
        var c = ChatSummary([]); let quietChats = c
        check("nothing going on: quiet", CurveState.of(levels: [.normal], chats: quietChats) == .quiet)
        check("a limit only at risk is no siren", CurveState.of(levels: [.warning], chats: quietChats) == .quiet)
        c = ChatSummary(ChatStore.sample(now: Date()))
        check("a waiting chat passes from left to right", CurveState.of(levels: [.warning], chats: c) == .yourTurn)
        check("a limit nearly out comes first", CurveState.of(levels: [.critical], chats: c) == .low)

        // An alert has a place in the notch even when its chip is hidden.
        chats.showChip = false; chats.test()
        check("a chat alert brings its chip", chats.chipShows)
        // A hidden account raises no alert.
        let quiet = UsageFeed(); NotchLayout.hiddenKinds = [.claude]
        let watch = ActivityTracker(feed: quiet)
        let low = ProviderUsage(kind: .claude, name: "Claude", windows: [LimitWindow(id: "s", span: .session, usedPercent: 97, resetsAt: Date().addingTimeInterval(4 * 3600))],
                                capturedAt: Date(), freshness: .live, sourceLabel: "")
        quiet.providers = [low]; check("a hidden account stays quiet", watch.current == nil)
        NotchLayout.hiddenKinds = []; watch.alertsOn = false; quiet.providers = [low]; check("limit alerts off: quiet", watch.current == nil)
        watch.alertsOn = true; check("limit alerts on: it speaks", watch.current?.severity == .critical)

        let after = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") as NSDictionary?
        let keys = Set((before?.allKeys ?? []) + (after?.allKeys ?? []) as? [String] ?? [])
        // The running Ebbrim remembers its own shown alerts meanwhile: not ours.
        let changed = keys.filter { $0 != "notch.islandStage" && !((before?[$0] as? NSObject)?.isEqual(after?[$0]) ?? (after?[$0] == nil)) }.sorted()
        check("the user's own settings were touched: \(changed)", changed.isEmpty)
        print("settings: \(passed) ok, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    /// `EBBRIM_SCROLLCHECK=1`: opens the servers card with 15 servers in a window
    /// that is never shown, sends the wheel the way AppKit does (hit test, then
    /// `scrollWheel`) and checks the list moves to its very last row.
    /// Exits 0 if it does, 1 if not. With `EBBRIM_SNAPSHOT=<folder>` too, it
    /// saves the card at the top, midway and at the end.
    private static func scrollCheck(feed: UsageFeed) {
        let sample = (1...15).map {
            LocalServer(pid: Int32($0), port: 3000 + $0, kind: "Vite", project: "project-\($0)", cpu: 1, memMB: 100)
        }
        let model = NotchModel()
        model.active = .servers
        let size = CGSize(width: 1200, height: 800)
        let store = ServerStore(sample: sample)
        let whole = NotchView(feed: feed, activity: ActivityTracker(feed: feed), servers: store, chats: ChatStore(), model: model,
                              onOpen: { _ in }, onKill: { _ in }, onOpenChat: { _ in })
        let host = whole.cards
        host.shouldCapture = { _ in true }
        host.list = { CardScrollers.list(model.active) }
        // At the screen's origin, so window points and screen points are the same.
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = whole
        func settle(_ s: TimeInterval) { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        settle(0.3)
        model.active = .none; settle(0.4)      // the card opens on a change of block
        model.active = .servers; settle(0.8)

        func find(_ v: NSView) -> NSScrollView? {
            (v as? NSScrollView) ?? v.subviews.lazy.compactMap(find).first
        }
        guard let list = find(host), let doc = list.documentView else { print("FAIL no scroll view"); exit(1) }
        let box = list.convert(list.bounds, to: nil)
        let at = NSPoint(x: box.midX, y: box.midY)
        print("list \(box), rows \(doc.frame.height)pt")
        let screenH = NSScreen.screens.first?.frame.height ?? size.height
        func wheel(_ dy: Int32) {
            guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0) else { return }
            cg.location = CGPoint(x: at.x, y: screenH - at.y)
            guard let e = NSEvent(cgEvent: cg) else { return }
            whole.hitTest(at)?.scrollWheel(with: e)
        }
        func shot(_ name: String) {
            guard let dir = ProcessInfo.processInfo.environment["EBBRIM_SNAPSHOT"] else { return }
            let r = host.convert(box.insetBy(dx: -30, dy: -60), from: nil)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: r) else { return }
            host.cacheDisplay(in: r, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent(name + ".png"))
        }
        let start = list.contentView.bounds.origin.y
        shot("servers-top")
        for i in 0..<40 {
            wheel(-40); settle(0.02)
            if i == 6 { settle(0.4); shot("servers-middle") }
        }
        settle(1.5)
        shot("servers-end")
        let end = list.contentView.bounds.origin.y
        let room = doc.frame.height - list.contentView.bounds.height
        let allRows = doc.frame.height > 15 * 40
        print("offset \(start) → \(end)")
        print("last offset \(room), all 15 rows in the list: \(allRows)")
        let ok = start < 4 && abs(end - room) < 4 && allRows
        print(ok ? "ok" : "FAIL")
        exit(ok ? 0 : 1)
    }

    /// Draws a view from a real window that is never shown, so scroll views,
    /// menus and text fields come out as they are (ImageRenderer can't).
    private static func saveWindow<V: View>(_ v: V, _ size: CGSize, _ name: String, _ dir: URL) {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: v)
        w.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
    }

    private static func save<V: View>(_ v: V, _ name: String, _ dir: URL) {
        let r = ImageRenderer(content: v.environment(\.colorScheme, .dark))
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent(name + ".png"))
    }
}

/// An AppKit view inside a SwiftUI picture.
private struct Embedded: NSViewRepresentable {
    let make: () -> NSView
    func makeNSView(context: Context) -> NSView { make() }
    func updateNSView(_ v: NSView, context: Context) {}
}
