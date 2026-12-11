import AkiCore
import AkiSidebar
import AkiText
import Foundation

/// `aki settings`: the Settings window's model for a shell that isn't Swift (SettingsModel),
/// a line of JSON each time it changes, and what the window changed back on stdin:
///   {"set": key, "value": v}               a setting (only SettingsModel.writable's)
///   {"toggle": key, "member": m, "on": b}  a list setting (on = left out of the list)
///   {"do": action}                         connect:claude|codex|cli, search, recentre,
///                                          clean-pictures, screenshots-scan, screenshots-trash
///   {"keys": {"mark": "…", "history": "…"}} the shortcuts as the system shows them
/// `--once` prints it once and ends.
enum SettingsHost {
    enum Event {
        case line(String)
        case terminals([AgentTerminal], [AgentSession])
        case limits([UsageLimits])
        case spend([String: TokenSpend])
        case disk(DiskUsage)
        case connected([String: Bool], [String: Bool])
        case screenshots(Screenshots?)
        case server(String?)
        case look
        case end
    }

    static func run(_ arguments: [String]) async {
        let env = ProcessInfo.processInfo.environment
        let domain = env["AKI_PREFS_DOMAIN"] ?? SidebarPreferences.domain
        let defaults = { UserDefaults(suiteName: domain) }
        let fixture = env["AKI_SIDEBAR_FIXTURE"].flatMap { try? Data(contentsOf: URL(filePath: $0)) }
            .flatMap { try? JSONDecoder().decode(SidebarHost.Fixture.self, from: $0) }
        let invocation = CLI.Invocation(arguments)
        var inputs = SettingsModel.Inputs()
        inputs.markKeys = invocation.option("--mark-keys") ?? ""
        inputs.historyKeys = invocation.option("--history-keys") ?? ""
        inputs.dataFolder = AkiHome.default.url.path
        func readPreferences() {
            let d = defaults()
            inputs.preferences = SidebarPreferences.load(from: d)
            inputs.language = AppLanguage(rawValue: d?.string(forKey: SettingsModel.Keys.language) ?? "") ?? .system
            inputs.screenshotsDays = d?.object(forKey: SettingsModel.Keys.screenshotsDays) as? Int ?? 30
            inputs.onboarded = d?.bool(forKey: SettingsModel.Keys.onboarded) ?? false
            L10n.language = inputs.language
            // The shortcuts the texts name ({mark}, {history}): this system's.
            if !inputs.markKeys.isEmpty { L10n.markKeys = inputs.markKeys }
            if !inputs.historyKeys.isEmpty { L10n.historyKeys = inputs.historyKeys }
        }
        readPreferences()
        let store = AnnotationStore(directory: AkiHome.default.url)
        let (events, feed) = AsyncStream<Event>.makeStream()
        let once = arguments.contains("--once")

        // What it shows: sessions every 10 s, limits, tokens and the disk every minute, the
        // connections once (and after each Connect), the settings every second (the sidebar
        // writes them too).
        @Sendable func scanTerminals() async {
            if let fixture {
                let terminals = fixture.terminals(now: Date())
                feed.yield(.terminals(terminals, fixture.sessions.map {
                    AgentSession(worktree: $0.worktree, branch: $0.branch,
                                 agents: [$0.agent.flatMap(AgentSession.Agent.init(rawValue:)) ?? .claude],
                                 working: $0.state == "working", pending: $0.pending?.count ?? 0, pendingComments: $0.pending ?? [])
                }))
                return
            }
            let pending = await store.list(.init(status: "pending")).annotations
            feed.yield(.terminals(AgentSessions.terminals(pending: pending), AgentSessions.scan(pending: pending)))
        }
        @Sendable func checkConnections() {
            Task.detached {
                var connected: [String: Bool] = [:]
                var installed: [String: Bool] = [:]
                for key in ["claude", "codex"] { connected[key] = AgentSetup.isConnected(key) }
                installed["cli"] = AgentSetup.isConnected("cli")
                feed.yield(.connected(connected, installed))
            }
        }
        Thread.detachNewThread {
            while let line = readLine(strippingNewline: true) { feed.yield(.line(line)) }
            feed.yield(.end)
        }
        Task.detached {
            while true {
                await scanTerminals()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        Task.detached {
            let ledger = TokenLedger()
            while true {
                let limits = fixture?.limits(now: Date()) ?? SidebarHost.readLimits()
                feed.yield(.limits(limits))
                let pending = await store.list(.init(status: "pending")).annotations
                feed.yield(.disk(DiskUsage.measure(pending: pending)))
                feed.yield(.server((try? await AkiClient().list()) != nil ? "127.0.0.1:\(Aki.defaultPort)" : nil))
                // With the bar running, its ledger reads the logs and writes the file: this one
                // only reads what it saved (two writers would lose each other's history).
                // (It says it's open, so the bar saves at every pass; read a moment later.)
                if SendMailbox.barRunning() {
                    SendMailbox.markSettingsOpen()
                    ledger.reloadSaved()
                } else {
                    ledger.update()
                }
                feed.yield(.spend(SidebarHost.spend(ledger, limits: limits)))
                try? await Task.sleep(for: .seconds(60))
            }
        }
        Task.detached {
            while true {
                try? await Task.sleep(for: .seconds(1))
                feed.yield(.look)
            }
        }
        checkConnections()

        var last = ""
        var pendingSources: Set<String> = once ? ["terminals", "limits", "disk", "connected", "spend"] : []
        func emit() {
            guard pendingSources.isEmpty else { return }
            let line = encode(SettingsModel.build(inputs))
            guard line != last else { return }
            print(line)
            fflush(stdout)
            last = line
        }
        for await event in events {
            switch event {
            case .line(let text):
                guard let data = text.data(using: .utf8), let message = try? JSONDecoder().decode(JSONValue.self, from: data),
                      case .object(let fields) = message else { continue }
                if let key = fields["set"]?.string, let value = fields["value"] {
                    set(key, value, in: defaults())
                } else if let key = fields["toggle"]?.string, let member = fields["member"]?.string,
                          case .bool(let on) = fields["on"] {
                    toggle(key, member, on: on, in: defaults())
                } else if let action = fields["do"]?.string {
                    await perform(action, fixture: fixture != nil, store: store, inputs: inputs, feed: feed, defaults: defaults(),
                                  connections: checkConnections, rescan: { Task.detached { await scanTerminals() } })
                } else if case .object(let keys) = fields["keys"] {
                    if let mark = keys["mark"]?.string { inputs.markKeys = mark }
                    if let history = keys["history"]?.string { inputs.historyKeys = history }
                }
                readPreferences()
            case .terminals(let terminals, let sessions):
                (inputs.terminals, inputs.sessions) = (terminals, sessions)
                pendingSources.remove("terminals")
            case .limits(let limits):
                inputs.limits = limits
                pendingSources.remove("limits")
            case .spend(let spend):
                inputs.spend = spend
                pendingSources.remove("spend")
            case .disk(let disk):
                inputs.disk = disk
                pendingSources.remove("disk")
            case .connected(let connected, let installed):
                (inputs.connected, inputs.installed) = (connected, installed)
                pendingSources.remove("connected")
            case .screenshots(let shots):
                inputs.screenshots = shots
            case .server(let server):
                inputs.server = server
            case .look:
                readPreferences()
            case .end:
                // (Printing once: no window to wait for.)
                if !once { return }
            }
            emit()
            if once, pendingSources.isEmpty { return }
        }
    }

    /// Writes one setting, only one the window may change and of the kind it holds.
    static func set(_ key: String, _ value: JSONValue, in defaults: UserDefaults?) {
        guard let defaults, let kind = SettingsModel.writable[key] else { return }
        switch (kind, value) {
        case ("bool", .bool(let on)): defaults.set(on, forKey: key)
        case ("int", .number(let n)): defaults.set(Int(n), forKey: key)
        case ("double", .number(let n)): defaults.set(n, forKey: key)
        case ("string", .string(let text)): defaults.set(text, forKey: key)
        default: return
        }
        // Fewer at most than at least: at least follows (as on the Mac).
        if key == SidebarPreferences.Key.maxTerminals, case .number(let n) = value,
           (defaults.object(forKey: SidebarPreferences.Key.minTerminals) as? Int ?? 3) > Int(n) {
            defaults.set(Int(n), forKey: SidebarPreferences.Key.minTerminals)
        }
        defaults.synchronize()
    }

    /// A list setting: `on` leaves `member` out of it (the lists hold what's hidden).
    static func toggle(_ key: String, _ member: String, on: Bool, in defaults: UserDefaults?) {
        guard let defaults, SettingsModel.writable[key] == "set" else { return }
        var list = Set(defaults.stringArray(forKey: key) ?? [])
        if on { list.remove(member) } else { list.insert(member) }
        defaults.set(Array(list).sorted(), forKey: key)
        defaults.synchronize()
    }

    static func perform(_ action: String, fixture: Bool, store: AnnotationStore, inputs: SettingsModel.Inputs,
                        feed: AsyncStream<Event>.Continuation, defaults: UserDefaults?,
                        connections: @escaping @Sendable () -> Void, rescan: @escaping @Sendable () -> Void) async {
        switch action {
        case let connect where connect.hasPrefix("connect:"):
            let key = String(connect.dropFirst("connect:".count))
            // A test connects nothing.
            guard !fixture, let binary = Bundle.main.executablePath else { return connections() }
            Task.detached {
                _ = AgentSetup.run(key, binary: binary)
                connections()
                rescan()
            }
        case "quit":
            // The bar quits Aki (for this session): asked through its outbox. (Not from a test.)
            if ProcessInfo.processInfo.environment["AKI_SIDEBAR_FIXTURE"] != nil {
                print("dry-run quit")
            } else {
                _ = SendMailbox.post(.init(quit: true))
            }
        case "search":
            rescan()
            connections()
        case "recentre":
            defaults?.set(0.5, forKey: SidebarPreferences.Key.along)
            defaults?.synchronize()
        case "clean-pictures":
            guard !fixture else { return }
            let pending = await store.list(.init(status: "pending")).annotations
            _ = DiskUsage.clean(pending: pending)
            feed.yield(.disk(DiskUsage.measure(pending: pending)))
        case "screenshots-scan":
            Task.detached { feed.yield(.screenshots(Screenshots.scan())) }
        case "screenshots-trash":
            guard let shots = inputs.screenshots else { return }
            if !fixture { _ = Screenshots.trash(shots.older(than: inputs.screenshotsDays)) }
            Task.detached { feed.yield(.screenshots(Screenshots.scan())) }
        default:
            break
        }
    }

    static func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
}
