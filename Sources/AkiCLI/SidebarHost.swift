import AkiCore
import AkiSidebar
import AkiText
import Foundation

/// `aki sidebar`: the bar for a shell that isn't Swift (Linux's GNOME extension). It
/// reads the pointer and the shell's news as JSON lines on stdin and writes back what to
/// draw (`{"scene": …}`) and what to do (`{"do": …}`), one line each, until stdin closes.
///
/// In: {"screen":[x,y,w,h],"work":[x,y,w,h]}  {"move":[x,y]}  {"leave":true}
///     {"press":[button,x,y]}  {"release":[button,x,y]}  {"card":[w,h]}  {"perform":"key"}
///     {"marking":bool,"queue":n}  {"destination":"id"}  {"keys":{"mark":"…","history":"…"}}
enum SidebarHost {
    enum Event: Sendable {
        case line(String)
        case terminals([AgentTerminal])
        case sessions([AgentSession])
        case extras([String: ClaudeStatus], [String: SentTotal])
        case spend([String: TokenSpend])
        case usage([UsageLimits])
        case preferences(SidebarPreferences)
        case delivery([String: DeliveryState], [String: DeliverWindow])
        /// "Search again" running (the searching ring) or over.
        case searching(Bool)
        /// Words for the shell to show (a send that didn't go).
        case notice(String)
        /// Something for the shell to do now (Settings on the first launch).
        case act(SidebarAction)
        /// The language chosen in Settings changed: the bar's words follow at once.
        case language(AppLanguage)
        case tick
        case end
    }

    /// `AKI_SIDEBAR_FIXTURE=file.json`: made-up sessions and limits instead of yours, and
    /// nothing done for real (marks aren't sent nor resolved): for tests and screenshots.
    /// `AKI_PREFS_DOMAIN`: the settings kept apart from yours.
    struct Fixture: Decodable {
        struct Session: Decodable {
            var id: String
            var agent: String?
            var name: String
            var worktree: String
            var branch: String?
            var state: String?
            var lastMessage: String?
            var pending: [String]?
            var undelivered: Int?
            var minutesAgo: Double?
            var context: Int?
            var model: String?
            var sentBytes: Int?
            var sentMarks: Int?
        }
        struct Usage: Decodable {
            var agent: String
            var week: Int?
            var weekResetsInHours: Double?
            var fiveHour: Int?
            var fiveHourResetsInMinutes: Double?
        }
        var sessions: [Session]
        var usage: [Usage]?
        var destination: String?

        func terminals(now: Date) -> [AgentTerminal] {
            sessions.map {
                AgentTerminal.sample(
                    id: $0.id, agent: $0.agent.flatMap(AgentSession.Agent.init(rawValue:)) ?? .claude, name: $0.name,
                    worktree: $0.worktree, branch: $0.branch, state: $0.state.flatMap(AgentTerminal.State.init(rawValue:)) ?? .idle,
                    lastMessage: $0.lastMessage, pendingComments: $0.pending ?? [], undelivered: $0.undelivered ?? 0,
                    updatedAt: now.addingTimeInterval(-60 * ($0.minutesAgo ?? 1)))
            }
        }

        /// The cards' extra lines: what each was sent, Claude Code's numbers.
        func extras(now: Date) -> ([String: ClaudeStatus], [String: SentTotal]) {
            let claude = usage?.first { $0.agent == "claude" }
            var status: [String: ClaudeStatus] = [:]
            var sent: [String: SentTotal] = [:]
            for s in sessions {
                if s.context != nil || (s.agent ?? "claude") == "claude" {
                    status[s.id] = ClaudeStatus(
                        model: s.model, contextPercent: s.context,
                        fiveHour: claude?.fiveHour.map { .init(percent: $0, resets: now.addingTimeInterval(60 * (claude?.fiveHourResetsInMinutes ?? 90))) },
                        week: claude?.week.map { .init(percent: $0, resets: now.addingTimeInterval(3600 * (claude?.weekResetsInHours ?? 100))) },
                        updated: now)
                }
                if let marks = s.sentMarks { sent[s.id] = SentTotal(bytes: s.sentBytes ?? 0, marks: marks) }
            }
            return (status, sent)
        }

        func limits(now: Date) -> [UsageLimits] {
            (usage ?? []).compactMap { u in
                guard let agent = AgentSession.Agent(rawValue: u.agent) else { return nil }
                return UsageLimits(
                    agent: agent,
                    fiveHour: u.fiveHour.map { .init(percent: $0, resets: now.addingTimeInterval(60 * (u.fiveHourResetsInMinutes ?? 90))) },
                    week: u.week.map { .init(percent: $0, resets: now.addingTimeInterval(3600 * (u.weekResetsInHours ?? 100))) },
                    updated: now.addingTimeInterval(-120))
            }
        }
    }

    static func run() async {
        let env = ProcessInfo.processInfo.environment
        let domain = env["AKI_PREFS_DOMAIN"] ?? SidebarPreferences.domain
        let fixture = env["AKI_SIDEBAR_FIXTURE"].flatMap { try? Data(contentsOf: URL(filePath: $0)) }
            .flatMap { try? JSONDecoder().decode(Fixture.self, from: $0) }
        var inputs = SidebarInputs()
        var onDisk = SidebarPreferences.load(from: UserDefaults(suiteName: domain))
        inputs.preferences = onDisk
        inputs.destination = fixture?.destination
        let session = SidebarSession(inputs: inputs)
        session.onPreferences = { new, old in
            new.save(over: old, to: UserDefaults(suiteName: domain))
            onDisk = new
        }
        let store = AnnotationStore(directory: AkiHome.default.url)
        let (events, feed) = AsyncStream<Event>.makeStream()
        // First launch: Get started, so Aki is set up before the first mark (as on the Mac).
        if fixture == nil, let defaults = UserDefaults(suiteName: domain), !defaults.bool(forKey: SettingsModel.Keys.onboarded) {
            defaults.set(true, forKey: SettingsModel.Keys.onboarded)
            defaults.synchronize()
            feed.yield(.act(SidebarAction("settings", id: "setup")))
        }
        // The one bar sends for History too (its requests in ~/.aki/outbox).
        let barLock = SendMailbox.hold()
        let courier = Courier(store: store, feed: feed, live: fixture == nil, shares: barLock != nil)

        // The shell's lines, on a thread of their own (reading blocks).
        Thread.detachNewThread {
            while let line = readLine(strippingNewline: true) { feed.yield(.line(line)) }
            feed.yield(.end)
        }
        // The sessions every 3 s (as the Mac's sidebar), the limits every minute, the
        // settings every 2 s (the Settings window may change them), time for the folds.
        if let fixture {
            feed.yield(.terminals(fixture.terminals(now: Date())))
            feed.yield(.usage(fixture.limits(now: Date())))
            // The "by agent" rings: the same sessions by folder.
            feed.yield(.sessions(fixture.sessions.map {
                AgentSession(worktree: $0.worktree, branch: $0.branch,
                             agents: [$0.agent.flatMap(AgentSession.Agent.init(rawValue:)) ?? .claude],
                             working: $0.state == "working", pending: $0.pending?.count ?? 0, pendingComments: $0.pending ?? [])
            }))
            let (status, sent) = fixture.extras(now: Date())
            feed.yield(.extras(status, sent))
            // Tokens from this computer's real logs (only read), to see the limits cards whole.
            let limits = fixture.limits(now: Date())
            Task.detached {
                let ledger = TokenLedger(home: AkiHome(url: FileManager.default.temporaryDirectory.appending(path: "aki-fixture")))
                ledger.update()
                feed.yield(.spend(Self.spend(ledger, limits: limits)))
            }
        } else {
        Task.detached {
            while true {
                let auto = SidebarPreferences.load(from: UserDefaults(suiteName: domain)).autoDeliver
                feed.yield(.terminals(await sessions(store: store, deliverHeld: true, auto: auto)))
                // The "by agent" rings: sessions by folder.
                feed.yield(.sessions(AgentSessions.scan(pending: await store.list(.init(status: "pending")).annotations)))
                // What each session was sent, and Claude Code's own numbers (the cards' lines).
                var sent: [String: SentTotal] = [:]
                for a in await store.list(.init()).annotations {
                    let key = a["session_id"]?.string ?? a["worktree"]?.string ?? ""
                    let size = a["size_bytes"]?.double.map(Int.init) ?? AnnotationStore.sizeInBytes(a)
                    sent[key, default: SentTotal(bytes: 0, marks: 0)].bytes += size
                    sent[key, default: SentTotal(bytes: 0, marks: 0)].marks += 1
                }
                feed.yield(.extras(ClaudeStatus.all(), sent))
                try? await Task.sleep(for: .seconds(3))
            }
        }
        // Housekeeping, once an hour (as the Mac's): old done marks go, pictures stay under the limit.
        Task.detached {
            while true {
                let prefs = SidebarPreferences.load(from: UserDefaults(suiteName: domain))
                _ = try? await store.forgetDone(olderThan: prefs.keepDays)
                let pending = await store.list(.init(status: "pending")).annotations
                _ = DiskUsage.trim(toMax: Int64(prefs.maxPicturesMB) * 1_000_000, pending: pending)
                try? await Task.sleep(for: .seconds(3600))
            }
        }
        let ledger = TokenLedger()
        Task.detached {
            var spendKey = ""
            var spendAt = Date.distantPast
            while true {
                let limits = Self.readLimits()
                feed.yield(.usage(limits))
                // Tokens and their $ (the limits cards): the logs read since the last pass;
                // once, the older ones by day (the streak, the busiest day).
                // Summed again only when the logs grew, the week moved, the day turned, or
                // every ten minutes (adding up the week for nothing new was most of the
                // Mac's idle time).
                let key = limits.map { "\($0.agent.rawValue)\($0.week?.resets?.timeIntervalSince1970 ?? 0)" }.sorted().joined()
                    + "|\(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)"
                if ledger.update() || key != spendKey || Date().timeIntervalSince(spendAt) > 600 {
                    spendKey = key
                    spendAt = Date()
                    feed.yield(.spend(Self.spend(ledger, limits: limits)))
                }
                // (Settings open reads what's saved: saved now, not in ten minutes.)
                if SendMailbox.settingsOpen() { ledger.flush() }
                if ledger.needsBackfill {
                    ledger.backfill()
                    feed.yield(.spend(Self.spend(ledger, limits: limits)))
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
        }
        Task.detached {
            while true {
                try? await Task.sleep(for: .seconds(2))
                let defaults = UserDefaults(suiteName: domain)
                let prefs = SidebarPreferences.load(from: defaults)
                feed.yield(.preferences(prefs))
                // Sending by itself turned off: the waits under way stop too.
                if !prefs.autoDeliver { Task { await courier.cancelWaits() } }
                let language = defaults?.string(forKey: SettingsModel.Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
                if language != L10n.language { feed.yield(.language(language)) }
                guard barLock != nil else { continue }
                for request in SendMailbox.take() {
                    if request.quit { feed.yield(.act(SidebarAction("quit"))) }
                    if let id = request.open, let line = String(data: (try? JSONSerialization.data(withJSONObject: ["perform": "open|" + id])) ?? Data(), encoding: .utf8) {
                        feed.yield(.line(line))
                    }
                    if !request.now.isEmpty { Task { await courier.now(request.now, all: request.all) } }
                    if !request.later.isEmpty {
                        Task { await courier.later(request.later, auto: prefs.autoDeliver, wait: Double(prefs.waitIdleSeconds)) }
                    }
                }
            }
        }
        // The clock: each minute (sessions go to rest, the limits' times run down) and at the
        // session's next deadline (a fold, a card going); nothing in between.
        Task.detached {
            while true {
                try? await Task.sleep(for: .seconds(60))
                feed.yield(.tick)
            }
        }
        var wake: Task<Void, Never>?
        var wakeAt: Date?

        var last = ""
        var minute = 0
        for await event in events {
            var actions: [SidebarAction] = []
            switch event {
            case .end:
                return
            case .terminals(let list):
                // Marks saved while no bar ran (it was starting over): they go after the wait.
                if !session.inputs.loaded, fixture == nil {
                    let waiting = list.filter { $0.undelivered > 0 }.map(\.id)
                    let prefs = session.inputs.preferences
                    if !waiting.isEmpty { Task { await courier.later(waiting, auto: prefs.autoDeliver, wait: Double(prefs.waitIdleSeconds)) } }
                }
                session.update { $0.terminals = list; $0.now = Date(); $0.loaded = true }
            case .sessions(let list):
                session.update { $0.sessions = list }
            case .spend(let spend):
                session.update { $0.spend = spend }
            case .extras(let status, let sent):
                session.update {
                    $0.claudeStatus = status
                    $0.sent = sent
                }
            case .usage(let list):
                session.update { $0.usage = list }
            case .searching(let on):
                session.update { $0.searching = on }
            case .notice(let words):
                actions = [SidebarAction("notify", text: words)]
            case .act(let action):
                actions = [action]
            case .language(let language):
                L10n.language = language
                session.update { $0.now = Date() }
            case .delivery(let states, let waits):
                session.update {
                    $0.delivery = states
                    $0.deliverAt = waits
                }
            case .preferences(let prefs):
                // Only a change on disk (the Settings window's, another Aki's): never undoes
                // what this bar is doing (a drag not saved yet).
                if prefs != onDisk, !session.pressing {
                    onDisk = prefs
                    session.update { $0.preferences = prefs }
                }
            case .tick:
                session.tick()
                // Sessions go to rest by the clock, the limits' times run down: looked at each minute.
                let now = Int(Date().timeIntervalSince1970 / 60)
                if now != minute {
                    minute = now
                    session.update { $0.now = Date() }
                }
            case .line(let line):
                actions = handle(line, session: session, store: store, courier: courier, feed: feed, live: fixture == nil) {
                    // Marks sent or resolved: the rings show it at once, not 3 s later.
                    Task.detached { feed.yield(.terminals(await sessions(store: store, deliverHeld: false))) }
                }
            }
            if let next = session.nextDeadline, next != wakeAt {
                wakeAt = next
                wake?.cancel()
                wake = Task.detached {
                    try? await Task.sleep(for: .seconds(max(0.01, next.timeIntervalSinceNow)))
                    if !Task.isCancelled { feed.yield(.tick) }
                }
            } else if session.nextDeadline == nil {
                wakeAt = nil
            }
            for action in actions { emit(["do": action]) }
            let scene = encode(["scene": session.scene])
            if scene != last {
                print(scene)
                fflush(stdout)
                last = scene
            }
        }
    }

    /// Each AI's limits as last reported.
    static func readLimits() -> [UsageLimits] {
        let claude = (UsageLimits.claude(from: ClaudeStatus.all()) ?? ClaudeAppUsage.read())?.current()
        let codex = UsageLimits.codex()?.current()
        return [claude, codex].compactMap { $0 }
    }

    static func spend(_ ledger: TokenLedger, limits: [UsageLimits]) -> [String: TokenSpend] {
        var result: [String: TokenSpend] = [:]
        for agent in ["claude", "codex"] {
            let week = limits.first { $0.agent.rawValue == agent }?.week?.resets
            result[agent] = TokenSpend.of(ledger.events(agent: agent), weekStart: week?.addingTimeInterval(-7 * 24 * 3600),
                                          daily: ledger.daily(agent: agent))
        }
        return result
    }

    /// The sessions a mark can go to, their marks counted (held marks sent once their agent stops asking).
    static func sessions(store: AnnotationStore, deliverHeld: Bool, auto: Bool = true) async -> [AgentTerminal] {
        let pending = await store.list(.init(status: "pending")).annotations
        let terminals = AgentSessions.terminals(pending: pending)
        if deliverHeld, pending.contains(where: { $0["delivery_held"] == .bool(true) }) {
            _ = await MarkSave.deliverHeld(store: store, terminals: terminals, aki: selfCommand, auto: auto)
        }
        return terminals
    }

    private static func handle(_ line: String, session: SidebarSession, store: AnnotationStore, courier: Courier,
                               feed: AsyncStream<Event>.Continuation, live: Bool,
                               changed: @escaping @Sendable () -> Void) -> [SidebarAction] {
        guard let data = line.data(using: .utf8),
            let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        func numbers(_ key: String) -> [Double]? { (message[key] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue } }
        func rect(_ v: [Double]?) -> SceneRect? { v.flatMap { $0.count == 4 ? SceneRect(x: $0[0], y: $0[1], w: $0[2], h: $0[3]) : nil } }
        var actions: [SidebarAction] = []
        if let screen = rect(numbers("screen")) {
            let work = rect(numbers("work")) ?? screen
            session.update {
                $0.screen = screen
                $0.workArea = work
            }
        }
        if let list = message["monitors"] as? [[String: Any]] {
            let monitors = list.compactMap { m -> SidebarMonitor? in
                func r(_ key: String) -> SceneRect? {
                    rect((m[key] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue })
                }
                guard let id = m["id"] as? String, let screen = r("screen") else { return nil }
                return SidebarMonitor(id: id, name: m["name"] as? String ?? id, screen: screen, work: r("work") ?? screen)
            }
            session.update { $0.monitors = monitors }
        }
        if let keys = message["keys"] as? [String: String] {
            session.update {
                if let mark = keys["mark"] { $0.markKeys = mark }
                $0.historyKeys = keys["history"]
            }
        }
        if message.keys.contains("destination") {
            session.update { $0.destination = message["destination"] as? String }
            // History numbers the sessions as the bar does, which depends on it.
            if live { SendMailbox.writeDestination(message["destination"] as? String) }
        }
        if let marking = message["marking"] as? Bool {
            session.update {
                $0.marking = marking
                $0.queuedMarks = (message["queue"] as? NSNumber)?.intValue ?? $0.queuedMarks
            }
        }
        if let move = numbers("move"), move.count == 2 { session.pointerMoved(x: move[0], y: move[1]) }
        if message["leave"] != nil { session.pointerLeft() }
        if let card = numbers("card"), card.count == 2 { session.cardLaidOut(width: card[0], height: card[1]) }
        if let press = numbers("press"), press.count == 3 { actions += session.pressed(button: Int(press[0]), x: press[1], y: press[2]) }
        if let release = numbers("release"), release.count == 3 { actions += session.released(button: Int(release[0]), x: release[1], y: release[2]) }
        if let key = message["perform"] as? String { actions += session.perform(key, fromCard: message["card"] as? Bool ?? false) }
        if message["menuClosed"] != nil { session.menuClosed() }
        // New marks saved by the shell: they go to their sessions after the wait.
        if let ids = message["deliverLater"] as? [String] {
            // The bar opens a moment and their rings pulse (the Mac's showDelivery).
            session.flash(ids)
            // Sent from marking: straight into each session's tab, busy or not, as the Mac's
            // didSend (the wait is only for marks that come in another way).
            Task { await courier.now(ids) }
        }

        // What the core does itself; the rest goes to the shell.
        var forShell: [SidebarAction] = []
        for action in actions {
            // (A send is the courier's, which pretends in a test.)
            switch live || ["deliver", "search"].contains(action.action) ? action.action : "" {
            case "deliver":
                // Typing into its tab takes a moment: the bar goes on meanwhile.
                if let id = action.id { Task { await courier.now([id], retry: true) } }
            case "open":
                // Its Orca tab first; then the shell brings the window that runs it to the front
                // (Orca's, or any other terminal's), found from the session's process.
                guard let id = action.id, let terminal = session.inputs.terminals.first(where: { $0.id == id }) else {
                    forShell.append(action)
                    continue
                }
                // (Orca can take seconds to answer: the bar goes on meanwhile.)
                Task.detached {
                    let tab = OrcaDelivery.show(terminal)
                    feed.yield(.act(SidebarAction("open", id: tab ? "tab" : nil, text: String(terminal.pid))))
                }
            case "resolve":
                if let id = action.id, let terminal = session.inputs.terminals.first(where: { $0.id == id }) {
                    let marks = terminal.pendingIDs
                    Task.detached {
                        let now = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(Date())
                        for mark in marks {
                            _ = try? await store.update(mark, with: ["status": .string("completed"), "resolved_at": .string(now)])
                        }
                        changed()
                    }
                }
            case "refresh":
                changed()
            case "search":
                // Everything looked at now, the limits too; the searching ring long enough to see.
                Task.detached {
                    feed.yield(.searching(true))
                    let started = Date()
                    if live {
                        feed.yield(.terminals(await sessions(store: store, deliverHeld: false)))
                        feed.yield(.usage(readLimits()))
                    }
                    let shown = Date().timeIntervalSince(started)
                    if shown < 1.2 { try? await Task.sleep(for: .seconds(1.2 - shown)) }
                    feed.yield(.searching(false))
                }
            case "move":
                // Its marks to another session: they're that one's now, and go to it again.
                let ids = (action.id ?? "").split(separator: "|").map(String.init)
                guard ids.count == 2,
                    let source = session.inputs.terminals.first(where: { $0.id == ids[0] }),
                    let target = session.inputs.terminals.first(where: { $0.id == ids[1] }) else { break }
                let prefs = session.inputs.preferences
                Task.detached {
                  // (With no send to the first session under way: none then marks them delivered.)
                  await MarkSave.whileNotSending(source.id) {
                    let pending = await store.list(.init(status: "pending")).annotations
                    for mark in pending
                    where mark["session_id"]?.string == source.id
                        || (mark["session_id"] == nil && mark["worktree"]?.string == source.worktree)
                    {
                        _ = try? await store.update(mark.id, with: [
                            "agent": .string(target.agent.rawValue), "session_name": .string(target.name), "terminal_app": .null,
                            "session_id": .string(target.id), "worktree": .string(target.worktree),
                            "delivered_at": .null, "read_at": .null,
                            // A send that failed or waited before was for the other session.
                            "delivery_failed": .null, "delivery_typing": .null, "delivery_held": .null, "delivery_held_at": .null,
                            "delivery_by_hand": .null,
                        ])
                    }
                  }
                    changed()
                    // …and go to it, as new marks do.
                    await courier.later([target.id], auto: prefs.autoDeliver, wait: Double(prefs.waitIdleSeconds))
                }
            default:
                forShell.append(action)
            }
        }
        return forShell
    }

    private static func encode<T: Encodable>(_ value: [String: T]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    private static func emit(_ value: [String: SidebarAction]) {
        print(encode(value))
        fflush(stdout)
    }
}

/// Sends marks to their sessions and keeps how it went for the send buttons (the Mac's
/// deliver and deliverLater): one send at a time per session; the wait before marks go
/// by themselves starts over with each new one; a busy session gets them once it's free.
actor Courier {
    private let store: AnnotationStore
    private let feed: AsyncStream<SidebarHost.Event>.Continuation
    private let live: Bool
    /// Whether History reads how sends go (this is the bar holding the lock).
    private let shares: Bool
    /// Sessions whose next send takes every open mark again (History's arrow).
    private var sendAll: Set<String> = []
    /// Sessions whose card button asked: marks whose typing broke off go again too.
    private var retry: Set<String> = []
    private var delivery: [String: DeliveryState] = [:]
    private var deliverAt: [String: DeliverWindow] = [:]
    private var sending: Set<String> = []
    private var sendAfter: Set<String> = []
    /// Each session's wait, with a token of its own: an older one never clears a newer.
    private var waits: [String: (token: UUID, task: Task<Void, Never>)] = [:]

    init(store: AnnotationStore, feed: AsyncStream<SidebarHost.Event>.Continuation, live: Bool, shares: Bool = false) {
        self.store = store
        self.feed = feed
        self.live = live
        self.shares = shares
    }

    private func publish() {
        feed.yield(.delivery(delivery, deliverAt))
        if shares { SendMailbox.write(delivery) }
    }

    private func terminals() async -> [AgentTerminal] {
        await SidebarHost.sessions(store: store, deliverHeld: false)
    }

    /// "Send now": straight into each session's tab, busy or not.
    func now(_ ids: [String], all: Bool = false, retry: Bool = false) async {
        if all { sendAll.formUnion(ids) }
        if retry { self.retry.formUnion(ids) }
        for id in ids {
            waits[id]?.task.cancel()
            waits[id] = nil
            deliverAt[id] = nil
        }
        publish()
        // Each session on its own (one's typing and result don't hold up the next).
        await withTaskGroup(of: Void.self) { group in
            for id in ids { group.addTask { await self.send(id) } }
        }
    }

    /// After new marks: once the wait is over, each session gets them, right away if
    /// it's free, else when it stops working (as long as some haven't gone).
    func later(_ ids: [String], auto: Bool, wait: Double) {
        guard auto else { return }
        for id in ids {
            waits[id]?.task.cancel()
            let token = UUID()
            deliverAt[id] = DeliverWindow(start: Date(), end: Date().addingTimeInterval(wait))
            let task = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                while let self, !Task.isCancelled {
                    let terminal = await self.terminals().first(where: { $0.id == id })
                    // Started over (new marks) or sent by hand meanwhile.
                    if Task.isCancelled { return }
                    guard let terminal, terminal.undelivered > 0 else { break }
                    // (Asking you something: not until you've answered.)
                    if terminal.state != .working, terminal.state != .shell, terminal.state != .waiting {
                        guard await self.ended(id, token) else { return }
                        await self.send(id, byHand: false)
                        return
                    }
                    try? await Task.sleep(for: .seconds(2))
                }
                if !Task.isCancelled { _ = await self?.ended(id, token) }
            }
            waits[id] = (token, task)
        }
        publish()
    }

    /// Every wait under way, called off (sending by itself was turned off).
    func cancelWaits() {
        guard !waits.isEmpty else { return }
        for (_, wait) in waits { wait.task.cancel() }
        waits = [:]
        deliverAt = [:]
        publish()
    }

    /// The wait `token` is over: false when a newer one took its place.
    private func ended(_ id: String, _ token: UUID) -> Bool {
        guard waits[id]?.token == token else { return false }
        waits[id] = nil
        deliverAt[id] = nil
        publish()
        return true
    }

    /// `byHand`: asked for (not the wait's own send), so a hold goes even with sending by itself off.
    private func send(_ id: String, byHand: Bool = true) async {
        // One at a time: asked meanwhile, it goes again once this one is over.
        guard !sending.contains(id) else { sendAfter.insert(id); return }
        sending.insert(id)
        delivery[id] = .sending
        publish()
        repeat {
            sendAfter.remove(id)
            let all = sendAll.remove(id) != nil
            let retryFailed = retry.remove(id) != nil
            if live {
                let result = await MarkSave.deliver(to: [id], store: store, aki: selfCommand, all: all, byHand: byHand, retryFailed: retryFailed)
                // (Nothing left to send, or another Aki sending it: no word on the button.)
                delivery[id] = result.reached.contains(id) ? .sent : result.held.contains(id) ? .held
                    : result.failed.contains(id) ? .failed : nil
            } else {
                try? await Task.sleep(for: .seconds(1))
                delivery[id] = .sent
            }
        } while sendAfter.contains(id)
        sending.remove(id)
        publish()
        // Not sent: said aloud too, the card may be closed (the bar has no other sign yet).
        if let state = delivery[id], state == .failed || state == .held {
            let name = await live ? terminals().first { $0.id == id }?.name : nil
            feed.yield(.notice(L10n.t(state == .held ? "It's asking you something: answer it first" : "Couldn't find its tab")
                + (name.map { " · \($0)" } ?? "")))
        }
        if live { feed.yield(.terminals(await terminals())) }
        // How it went, shown for three seconds (unless another send starts meanwhile).
        let shown = delivery[id]
        try? await Task.sleep(for: .seconds(3))
        if !sending.contains(id), delivery[id] == shown {
            delivery[id] = nil
            publish()
        }
    }
}
