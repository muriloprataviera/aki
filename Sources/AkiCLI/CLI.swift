import AkiCore
import AkiSidebar
import AkiText
import Foundation

/// The `aki` command, the same on every system: each system's binary hands it its
/// arguments, plus the commands only that system has (`extra`).
public enum CLI {
    public typealias Command = @Sendable ([String]) async throws -> Void

    public static let usage = """
        aki \(Aki.version) — point at anything on screen, your coding agent reads it.

        usage:
          aki list [--all] [--status S]   pending marks for this worktree (--all: every worktree and site)
          aki wait [--idle N]             block until new marks arrive here and the user pauses N s (default 5)
          aki show CODE...                these marks, from any terminal (codes like df9f68, or ids)
          aki done CODE...                mark as resolved (codes or ids)
          aki delete ID...                delete
          aki sessions                    agents running now, grouped by worktree (what the sidebar shows)
          aki usage                       limits and tokens used by Claude and Codex on this computer (cost at API prices)
          aki mcp                         MCP server over stdio (add with: claude mcp add aki -- aki mcp)
          aki app                         open the app (sidebar + server)
          aki serve [--port N]            run only the annotations server, in the foreground (default \(Aki.defaultPort))
          aki --version

        The worktree is the git root of the current folder (override with AKI_WORKTREE).
        """

    /// Runs the command in `arguments` (without the program's name) and exits.
    public static func run(_ arguments: [String], extra: [String: Command] = [:]) async -> Never {
        // Line-buffered so logs show up right away when stdout goes to a file.
        setvbuf(stdout, nil, _IOLBF, 0)
        do {
            if let name = arguments.first, let command = extra[name] {
                try await command(arguments)
            } else {
                try await run(Invocation(arguments))
            }
        } catch {
            fail("\(error)")
        }
        exit(0)
    }

    public static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("aki: \(message)\n".utf8))
        exit(1)
    }

    /// The agent session this command runs under (found by walking up to its `claude`).
    public static var currentSession: ClaudeSession? { ClaudeSessions.session(ofAncestorsOf: getpid()) }

    /// Its id as the sidebar knows it: Claude's session id, or "codex:<pid>" for the others.
    public static var currentSessionID: String? {
        currentSession?.sessionId ?? AgentSessions.agentID(ofAncestorsOf: getpid())
    }

    public static var currentWorktree: String {
        if let custom = ProcessInfo.processInfo.environment["AKI_WORKTREE"], !custom.isEmpty { return custom }
        return Worktree.root(of: FileManager.default.currentDirectoryPath)
    }

    public static func makeClient() -> AkiClient {
        do { return try AkiClient() } catch { fail("can't read the token in \(AkiHome.default.tokenURL.path): \(error)") }
    }

    /// The arguments of one run, and their options.
    public struct Invocation {
        public let arguments: [String]
        public init(_ arguments: [String]) { self.arguments = arguments }

        public func option(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name) else { return nil }
            guard index + 1 < arguments.count else { fail("\(name) needs a value") }
            return arguments[index + 1]
        }
    }

    private static func run(_ invocation: Invocation) async throws {
        let arguments = invocation.arguments
        // The language chosen in Settings (else the system's), for every text it prints.
        let domain = ProcessInfo.processInfo.environment["AKI_PREFS_DOMAIN"] ?? "ai.useaki.Aki"
        if let chosen = UserDefaults(suiteName: domain)?.string(forKey: "appLanguage"), let language = AppLanguage(rawValue: chosen) {
            L10n.language = language
        }
        switch arguments.first {
        case "list":
            let client = makeClient()
            let all = try await client.list(status: invocation.option("--status") ?? "pending")
            if arguments.contains("--all") {
                print(all.isEmpty ? "no annotations" : AnnotationText.render(all))
                return
            }
            let worktree = currentWorktree
            let session = currentSession
            let filter = WorktreeFilter(worktree: worktree, sessionId: session?.sessionId ?? currentSessionID)
            let mine = all.filter(filter.matches)
            print("# worktree: \(worktree)")
            if let session { print("# session: \(session.name ?? session.sessionId)") }
            print("# ports served from it: \(filter.ports.sorted().map(String.init).joined(separator: ", ").ifEmpty("none"))")
            print("# \(mine.count) annotation(s) for this worktree")
            if !mine.isEmpty { print("\n" + AnnotationText.render(mine)) }
            await client.markRead(mine)
            if all.count > mine.count { print("\n# \(all.count - mine.count) other(s) elsewhere (aki list --all)") }

        case "wait":
            let saved = (UserDefaults(suiteName: "ai.useaki.Aki")?.object(forKey: "waitIdleSeconds") as? Int).map { Double(max($0, 1)) }
            let idle = invocation.option("--idle").flatMap(Double.init) ?? saved ?? 5
            let worktree = currentWorktree
            print("# waiting for annotations in \(worktree)")
            let waitClient = makeClient()
            let fresh = try await Waiter.waitForNew(
                client: waitClient, worktree: worktree, sessionId: currentSessionID, idle: .seconds(idle))
            await waitClient.markRead(fresh)
            print("# \(fresh.count) new annotation(s)\n")
            print(AnnotationText.render(fresh))

        case "move-to-mark-folders":
            // What the app does once on launch: pictures from the old layout into each mark's folder.
            let moved = try await AnnotationStore(directory: AkiHome.default.url).moveToMarkFolders()
            print("moved \(moved)")

        case "show":
            // By code: the message typed to the agent names them, so any terminal can read them.
            let tokens = Array(arguments.dropFirst())
            guard !tokens.isEmpty else { fail("which marks? (codes like df9f68)") }
            let client = makeClient()
            var all = try await client.list(status: "pending")
            all += try await client.list(status: "completed").filter { done in !all.contains { $0.id == done.id } }
            let (found, problems) = MarkFolder.resolve(tokens, in: all)
            problems.forEach { print("# \($0)") }
            guard !found.isEmpty else { fail("no marks found") }
            print("# \(found.count) mark(s)")
            print("\n" + AnnotationText.render(found))
            await client.markRead(found.filter { $0.status != "completed" })

        case "done", "delete":
            let tokens = Array(arguments.dropFirst())
            guard !tokens.isEmpty else { fail("which id?") }
            let client = makeClient()
            // Codes (df9f68, #df9f68) or full ids.
            var ids = tokens.filter { $0.hasPrefix("aki_") }
            let codes = tokens.filter { !$0.hasPrefix("aki_") }
            if !codes.isEmpty {
                var all = try await client.list(status: "pending")
                all += try await client.list(status: "completed").filter { done in !all.contains { $0.id == done.id } }
                let (found, problems, unknown) = MarkFolder.resolveAll(codes, in: all)
                ids += found.map(\.id)
                // Not found as a code among pending and done marks: taken as a full id
                // (an archived mark, one from the API); the server says if it exists.
                let asIDs = unknown.filter { !$0.hasPrefix("#") }
                ids += asIDs
                problems.filter { p in !asIDs.contains { p == "no mark \($0)" } }.forEach { print("# \($0)") }
            }
            guard !ids.isEmpty else { fail("no marks found") }
            for id in ids {
                if arguments.first == "done" {
                    try await client.update(
                        id, ["status": "completed",
                             "resolved_at": .string(Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(Date()))])
                    print("resolved \(id)")
                } else {
                    try await client.delete(id)
                    print("deleted \(id)")
                }
            }

        case "terminals":
            if ProcessInfo.processInfo.environment["AKI_TIMING"] == "1" {
                let clock = ContinuousClock()
                var t0 = clock.now
                let live = ClaudeSessions.live()
                print("live", live.count, clock.now - t0); t0 = clock.now
                for s in live { _ = ClaudeSessions.title(sessionId: s.sessionId, cwd: s.cwd) }
                print("titles", clock.now - t0); t0 = clock.now
                for s in live { _ = ClaudeSessions.lastAgentMessage(sessionId: s.sessionId, cwd: s.cwd) }
                print("messages", clock.now - t0); t0 = clock.now
                for s in live { _ = Worktree.root(of: s.cwd) }
                print("roots", clock.now - t0); t0 = clock.now
            }
            // For a shell that isn't Swift (Linux's GNOME extension): the sessions a mark can go to.
            // --watch: one line of JSON each time they change (looked at every 3 s, as the Mac's
            // sidebar does), until the shell that started it goes.
            if arguments.contains("--json") || arguments.contains("--watch") {
                let store = AnnotationStore(directory: AkiHome.default.url)
                let parent = getppid()
                var last = ""
                repeat {
                    let pending = await store.list(.init(status: "pending")).annotations
                    // (A test's own sessions under AKI_SIDEBAR_FIXTURE: none of this computer's.)
                    let terminals = HistoryHost.terminals(pending: pending)
                    // Marks held while their agent asked you something: they go once it stops.
                    if arguments.contains("--watch"), !HistoryHost.fixture, pending.contains(where: { $0["delivery_held"] == .bool(true) }) {
                        let auto = SidebarPreferences.load(from: UserDefaults(suiteName: ProcessInfo.processInfo.environment["AKI_PREFS_DOMAIN"]
                            ?? SidebarPreferences.domain)).autoDeliver
                        _ = await MarkSave.deliverHeld(store: store, terminals: terminals, aki: selfCommand, auto: auto)
                    }
                    let line = json(.array(terminals.map(terminalJSON)))
                    if line != last {
                        print(line)
                        fflush(stdout)
                        last = line
                    }
                    guard arguments.contains("--watch") else { return }
                    try? await Task.sleep(for: .seconds(3))
                } while getppid() == parent
                return
            }
            for t in AgentSessions.terminals() {
                let message = (t.lastMessage ?? "").prefix(70)
                print("\(t.agent.rawValue.padding(toLength: 6, withPad: " ", startingAt: 0)) \(t.state.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) \(t.name.prefix(30).padding(toLength: 30, withPad: " ", startingAt: 0)) \(URL(filePath: t.worktree).lastPathComponent)  — \(message)")
            }

        case "sessions":
            for session in AgentSessions.scan() {
                let state = [session.listening ? "listening" : nil, session.working ? "working" : nil].compactMap { $0 }
                print("\(session.worktree)  [\(session.branch ?? "-")]  \(session.agents.map(\.rawValue).joined(separator: "+"))  \(state.joined(separator: ","))")
            }

        case "recent":
            // The last week's conversations, open or closed (the History's Sessions tab).
            let started = Date()
            let entries = SessionHistory.recent()
            for entry in entries.prefix(40) {
                let when = entry.updated.formatted(date: .abbreviated, time: .shortened)
                print("\(entry.agent.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0)) \(when)  \(entry.title ?? "—")  ·  \(URL(filePath: entry.cwd).lastPathComponent)")
            }
            print("\(entries.count) conversations in 7 days (\(String(format: "%.2f", Date().timeIntervalSince(started))) s)")

        case "settings":
            await SettingsHost.run(Array(arguments.dropFirst()))

        case "history":
            await HistoryHost.run(Array(arguments.dropFirst()))

        case "sidebar":
            // The bar for a shell that isn't Swift: pointer in, what to draw out (SidebarHost).
            await SidebarHost.run()

        case "limits":
            // For a shell that isn't Swift (Linux's GNOME extension): one ring per AI account, as
            // the Mac's sidebar shows it by default (the week in big, today's pace under it).
            // --watch: a line each time they change, looked at each minute, until the shell goes.
            let parent = getppid()
            var last = ""
            repeat {
                let claude = (UsageLimits.claude(from: ClaudeStatus.all()) ?? ClaudeAppUsage.read())?.current()
                let codex = UsageLimits.codex()?.current()
                var rings: [JSONValue] = []
                for limits in [claude, codex].compactMap({ $0 }) {
                    // The week, or the first share this AI reports (some plans have only a month).
                    guard let (main, share) = [("week", limits.week), ("month", limits.month), ("5h", limits.fiveHour)]
                        .first(where: { $0.1 != nil }).map({ ($0.0, $0.1!) }) else { continue }
                    var ring: [String: JSONValue] = [
                        "agent": .string(limits.agent.rawValue),
                        "metric": .string(main),
                        "percent": .number(Double(share.percent)),
                        "band": .string(UsageLimits.band(share.percent)),
                    ]
                    if let week = limits.week, let pace = UsageLimits.pace(of: week) {
                        ring["pace"] = .number(Double(pace))
                        ring["pace_band"] = .string(UsageLimits.band(pace, pace: true))
                    }
                    rings.append(.object(ring))
                }
                let line = json(.array(rings))
                if line != last {
                    print(line)
                    fflush(stdout)
                    last = line
                }
                guard arguments.contains("--watch") else { return }
                try? await Task.sleep(for: .seconds(60))
            } while getppid() == parent

        case "usage":
            let ledger = TokenLedger()
            ledger.update()
            let claude = (UsageLimits.claude(from: ClaudeStatus.all()) ?? ClaudeAppUsage.read())?.current()
            let codex = UsageLimits.codex()?.current()
            for (agent, limits) in [("claude", claude), ("codex", codex)] {
                let weekStart = limits?.week?.resets.map { $0.addingTimeInterval(-7 * 24 * 3600) }
                let spend = TokenSpend.of(ledger.events(agent: agent), weekStart: weekStart)
                print(agent)
                if let week = limits?.week { print("  week      \(week.percent)%") }
                if let five = limits?.fiveHour { print("  5h        \(five.percent)%") }
                if agent == "claude" {
                    // Both sources, to see which one each number comes from.
                    if let app = ClaudeAppUsage.read()?.current() {
                        print("  app       week \(app.week?.percent ?? 0)% · 5h \(app.fiveHour?.percent ?? 0)% (Claude app, \(app.updated.formatted(date: .omitted, time: .shortened)))")
                    }
                }
                print("  today     \(TokenSpend.short(spend.today.tokens)) tokens · \(TokenSpend.money(spend.today.cost))")
                print("  week      \(TokenSpend.short(spend.week.tokens)) tokens · \(TokenSpend.money(spend.week.cost))")
                for project in spend.projects.prefix(3) {
                    print("    \(URL(filePath: project.path).lastPathComponent)  \(Int(project.share * 100))%  \(TokenSpend.money(project.total.cost))")
                }
            }

        case "strings":
            // Aki's texts in the language in use (or --lang xx), for a shell that isn't Swift.
            let code = invocation.option("--lang") ?? L10n.code
            let table = L10n.table(code: code).mapValues { JSONValue.string($0) }
            print(json(.object(["lang": code.map { .string($0) } ?? "en", "table": .object(table)])))

        case "mark-save":
            // Marks from a shell that isn't Swift, as JSON on stdin (see MarkSave.Request);
            // --deliver types them into their sessions' Orca tabs right away.
            let input = FileHandle.standardInput.readDataToEndOfFile()
            let requests: [MarkSave.Request]
            do { requests = try JSONDecoder().decode([MarkSave.Request].self, from: input) } catch { fail("bad marks: \(error)") }
            let store = AnnotationStore(directory: AkiHome.default.url)
            var result = MarkSave.Result()
            if !requests.isEmpty {
                result = await MarkSave.save(requests, terminals: HistoryHost.terminals(), store: store)
            }
            var delivery = MarkSave.Delivery()
            // (A test types into no terminal.)
            if arguments.contains("--deliver"), !HistoryHost.fixture, !result.sessions.isEmpty {
                delivery = await MarkSave.deliver(to: result.sessions, store: store, aki: selfCommand)
            }
            print(json(.object([
                "saved": .array(result.saved.map { .string($0) }), "failed": .array(result.failed.map { .number(Double($0)) }),
                "sessions": .array(result.sessions.map { .string($0) }), "delivered": .array(delivery.reached.map { .string($0) }),
                "held": .array(delivery.held.map { .string($0) }),
            ])))

        case "mcp":
            await MCPServer(client: makeClient(), worktree: currentWorktree, sessionId: currentSessionID).run()

        case "serve":
            var port = Aki.defaultPort
            if let value = invocation.option("--port") {
                guard let parsed = UInt16(value) else { fail("--port needs a number") }
                port = parsed
            }
            let home = AkiHome.default
            let token: String
            do { token = try home.token() } catch { fail("can't create \(home.tokenURL.path): \(error)") }
            let api = AkiAPI(store: AnnotationStore(directory: home.url), token: token)
            let server = HTTPServer(port: port) { await api.handle($0) }
            do {
                let actual = try await server.start()
                print("aki listening on http://127.0.0.1:\(actual) (data in \(home.url.path))")
            } catch {
                fail("can't listen on port \(port): \(error)")
            }
            // Started by a shell (Linux's GNOME extension): gone with it, never left behind.
            let parent = getppid()
            while true {
                try await Task.sleep(for: .seconds(arguments.contains("--with-parent") ? 2 : 3600))
                if arguments.contains("--with-parent"), getppid() != parent { exit(0) }
            }

        case "--version", "version":
            print(Aki.version)

        default:
            print(usage)
        }
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

/// How an agent's terminal calls this very command: `aki` when that's what its PATH
/// finds, else this binary's own path (quoted), as the Mac app does.
var selfCommand: String {
    #if os(Linux)
    let me = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? CommandLine.arguments[0]
    #else
    let me = URL(filePath: CommandLine.arguments[0]).resolvingSymlinksInPath().path
    #endif
    // Only the PATH: a bare `aki` that the terminal wouldn't find is no use.
    for folder in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
        let candidate = URL(filePath: "\(folder)/aki")
        guard FileManager.default.isExecutableFile(atPath: candidate.path) else { continue }
        return candidate.resolvingSymlinksInPath().path == URL(filePath: me).resolvingSymlinksInPath().path ? "aki" : quoted(me)
    }
    return quoted(me)
}

private func quoted(_ path: String) -> String {
    "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// A session as a shell draws it: its ring, its label and its card.
private func terminalJSON(_ t: AgentTerminal) -> JSONValue {
    .object([
        "id": .string(t.id), "name": .string(t.name), "agent": .string(t.agent.rawValue),
        "agent_name": .string(t.agent.displayName), "state": .string(t.state.rawValue),
        "worktree": .string(t.worktree), "project": .string(URL(filePath: t.worktree).lastPathComponent),
        "branch": t.branch.map { .string($0) } ?? .null,
        "last_message": t.lastMessage.map { .string(String($0.prefix(400))) } ?? .null,
        "pending": .number(Double(t.pending)), "pending_comments": .array(t.pendingComments.map { .string($0) }),
        "in_orca": .bool(t.orcaHandle != nil),
        "updated_at": t.updatedAt.map { .number($0.timeIntervalSince1970) } ?? .null,
        "last_used": t.lastUsed == .distantPast ? .null : .number(t.lastUsed.timeIntervalSince1970),
    ])
}

private func json(_ value: JSONValue) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
}
