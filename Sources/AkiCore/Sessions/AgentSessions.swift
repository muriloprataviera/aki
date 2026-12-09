import Foundation

/// A worktree with coding agents open in it, as shown in the sidebar.
public struct AgentSession: Identifiable, Equatable, Sendable {
    public enum Agent: String, CaseIterable, Sendable { case claude, codex, gemini, grok, opencode, cursor }

    public var id: String { worktree }
    public var worktree: String
    public var branch: String?
    public var agents: [Agent]
    /// An `aki wait` is running here: the agent picks up new marks by itself.
    public var listening: Bool
    /// An agent here is using CPU right now.
    public var working: Bool
    public var pending: Int
    /// Comments of the latest pending marks, newest first (up to 3).
    public var pendingComments: [String] = []

    public var name: String { URL(filePath: worktree).lastPathComponent }

    public init(worktree: String, branch: String? = nil, agents: [Agent], listening: Bool = false, working: Bool = false,
                pending: Int = 0, pendingComments: [String] = []) {
        self.worktree = worktree
        self.branch = branch
        self.agents = agents
        self.listening = listening
        self.working = working
        self.pending = pending
        self.pendingComments = pendingComments
    }
}

/// Finds running agents (`claude`, `codex`) and groups them by worktree.
public enum AgentSessions {
    public struct Process: Equatable, Sendable {
        public var pid: Int32
        public var cpu: Double
        public var command: String
    }

    public enum Kind: Equatable, Sendable { case agent(AgentSession.Agent), wait }

    /// The agents busy in headless runs (`codex exec`, `codex review`, `claude -p`): no
    /// session of their own, but they spend the account's limits all the same.
    public static func headlessBusy() -> Set<AgentSession.Agent> {
        Set(runningProcesses().compactMap { headless($0.command) })
    }

    /// A Code session of the Claude app: its own Claude Code (kept under the app's
    /// Application Support folder), talking to the app in stream-json.
    public static func isClaudeAppSession(_ command: String) -> Bool {
        command.contains("/Application Support/Claude/claude-code/") && command.contains("/MacOS/claude ")
            && command.contains("--input-format") && command.contains("stream-json")
    }

    /// The session's id in its command: `--resume=<id>`, `--session-id=<id>` (or with a space).
    public static func sessionID(in command: String) -> String? {
        let words = words(of: command)
        for (index, word) in words.enumerated() {
            for flag in ["--resume", "--session-id"] {
                if word.hasPrefix(flag + "=") { return String(word.dropFirst(flag.count + 1)) }
                if word == flag, index + 1 < words.count, !words[index + 1].hasPrefix("-") { return words[index + 1] }
            }
        }
        return nil
    }

    /// A command's words. A folder with a space in its path ("Application Support",
    /// where the Claude app keeps its own Claude Code) stays one word.
    static func words(of command: String) -> [String] {
        command.replacingOccurrences(of: "/Application Support/", with: "/Application\u{1}Support/")
            .split(separator: " ").map { $0.replacingOccurrences(of: "\u{1}", with: " ") }
    }

    public static func headless(_ command: String) -> AgentSession.Agent? {
        remembered(command, in: \.headless) { lookUpHeadless(command) }
    }

    /// What a command is, worked out once per command line: the same few hundred
    /// processes are looked at three times every three seconds.
    private struct Known { var kind: [String: Kind?] = [:], headless: [String: AgentSession.Agent?] = [:] }
    nonisolated(unsafe) private static var known = Known()
    private static let knownLock = NSLock()

    private static func remembered<T>(_ command: String, in table: WritableKeyPath<Known, [String: T?]>, _ work: () -> T?) -> T? {
        if let found = knownLock.withLock({ known[keyPath: table][command] }) { return found }
        let value = work()
        knownLock.withLock {
            if known[keyPath: table].count > 5000 { known[keyPath: table].removeAll() }
            known[keyPath: table][command] = .some(value)
        }
        return value
    }

    private static func lookUpHeadless(_ command: String) -> AgentSession.Agent? {
        let words = words(of: command)
        guard let first = words.first else { return nil }
        var program = URL(filePath: first).lastPathComponent
        var rest = Array(words.dropFirst())
        // CLIs written in JavaScript run as `node …/bin/<name>`.
        if program == "node" || program == "bun", let script = rest.first {
            program = URL(filePath: script).lastPathComponent
            rest = Array(rest.dropFirst())
        }
        switch program {
        case "codex":
            // The subcommand, past the options and their values.
            let takesValue: Set<String> = ["-c", "--config", "-m", "--model", "-p", "--profile", "-s", "--sandbox",
                                           "-a", "--ask-for-approval", "-C", "--cd", "-i", "--image", "--enable", "--disable"]
            var skip = false
            for word in rest {
                if skip { skip = false; continue }
                if word.hasPrefix("-") { skip = takesValue.contains(word); continue }
                return ["exec", "e", "review"].contains(word) ? .codex : nil
            }
            return nil
        case "claude":
            return rest.contains("-p") || rest.contains("--print") ? .claude : nil
        default:
            return nil
        }
    }

    /// Interactive agent sessions and `aki wait` listeners; headless runs
    /// (`claude -p`, `codex exec`, `codex review`) don't count.
    public static func classify(_ command: String) -> Kind? {
        remembered(command, in: \.kind) { lookUpKind(command) }
    }

    private static func lookUpKind(_ command: String) -> Kind? {
        let words = words(of: command)
        guard let first = words.first else { return nil }
        var program = URL(filePath: first).lastPathComponent
        var rest = Array(words.dropFirst())
        // CLIs written in JavaScript run as `node …/bin/<name>`.
        if program == "node" || program == "bun", let script = rest.first {
            program = URL(filePath: script).lastPathComponent
            rest = Array(rest.dropFirst())
            // Codex's node wrapper starts its own binary, which is the one counted.
            if program == "codex" { return nil }
        }
        let flags = Set(rest)
        // The subcommand: the first word that isn't an option or an option's value
        // (`codex -c model=x review` is a review, not a session).
        let takesValue: Set<String> = ["-c", "--config", "-m", "--model", "-p", "--profile", "-s", "--sandbox",
                                       "-a", "--ask-for-approval", "-C", "--cd", "-i", "--image", "--enable", "--disable"]
        var sub: String?
        var skip = false
        for word in rest {
            if skip { skip = false; continue }
            if word.hasPrefix("-") { skip = takesValue.contains(word); continue }
            sub = word
            break
        }
        switch program {
        case "claude":
            return flags.isDisjoint(with: ["-p", "--print", "mcp", "config", "update"]) ? .agent(.claude) : nil
        case "codex":
            guard let sub else { return .agent(.codex) }
            // Headless runs and the ChatGPT app's own helpers (app-server, sandbox) aren't sessions.
            return ["exec", "exec-server", "review", "mcp", "mcp-server", "login", "apply", "app-server", "sandbox", "debug", "completion"]
                .contains(sub) ? nil : .agent(.codex)
        case "gemini":
            return flags.isDisjoint(with: ["-p", "--prompt", "mcp"]) ? .agent(.gemini) : nil
        case "grok":
            return flags.isDisjoint(with: ["-p", "--prompt"]) ? .agent(.grok) : nil
        case "opencode":
            return sub == nil || sub == "tui" ? .agent(.opencode) : nil
        case "cursor-agent":
            return flags.isDisjoint(with: ["-p", "--print"]) ? .agent(.cursor) : nil
        case "aki", "Aki":
            return sub == "wait" ? .wait : nil
        default:
            return nil
        }
    }

    /// One `ps` and one `lsof` for everything, so it's cheap to call every few seconds.
    public static func scan(pending: [Annotation] = []) -> [AgentSession] {
        let all = runningProcesses()
        let processes = all.compactMap { p in classify(p.command).map { (p, $0) } }
        let apps = DesktopApps.running(in: all)
        guard !processes.isEmpty || !apps.isEmpty else { return [] }
        let cwds = workingDirectories(of: processes.map(\.0.pid))

        var sessions: [String: AgentSession] = [:]
        // The agents' desktop apps: a place of their own each, as in `terminals`.
        for app in apps {
            let agent = DesktopApps.known[app.bundleID] ?? .codex
            sessions[String(app.path.dropLast(4))] = AgentSession(
                worktree: String(app.path.dropLast(4)), branch: nil, agents: [agent], listening: false,
                working: agent == .codex && DesktopApps.codexWorking(app: app.pid, processes: all), pending: 0)
        }
        var roots: [String: String] = [:]
        for (process, kind) in processes {
            guard let cwd = cwds[process.pid], cwd != "/" else { continue }
            let root = roots[cwd] ?? Worktree.root(of: cwd)
            roots[cwd] = root
            var session = sessions[root] ?? AgentSession(
                worktree: root, branch: nil, agents: [], listening: false, working: false, pending: 0)
            switch kind {
            case .agent(let agent):
                session.agents.append(agent)
                session.working = session.working || process.cpu >= 8
            case .wait:
                session.listening = true
            }
            sessions[root] = session
        }

        // The ports' owners (the costliest look-up of a pass) only for marks that need them:
        // a localhost page's, with no folder of their own.
        let needsPorts = pending.contains { $0["worktree"]?.string == nil && $0["url"]?.string.flatMap(Worktree.localPort(of:)) != nil }
        let portOwners = !needsPorts ? [:] : Dictionary(
            Worktree.listeningPorts().compactMap { port, pid in cwds[pid].map { (port, $0) } },
            uniquingKeysWith: { first, _ in first })
        return sessions.values
            .filter { !$0.agents.isEmpty }
            .map { session in
                var session = session
                session.branch = apps.contains { $0.path.dropLast(4) == session.worktree } ? nil : branch(of: session.worktree)
                let mine = pending.filter { annotation in
                    if let tagged = annotation["worktree"]?.string { return tagged == session.worktree }
                    guard let url = annotation["url"]?.string, let port = Worktree.localPort(of: url),
                        let owner = portOwners[port]
                    else { return false }
                    return owner == session.worktree || owner.hasPrefix(session.worktree + "/")
                }
                session.pending = mine.count
                session.pendingComments = mine
                    .sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }
                    .prefix(3)
                    .map { $0["comment"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "(no text)" }
                return session
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The non-Claude agent this process runs under ("codex:<pid>", the id the
    /// sidebar gives it), found by walking up the parent processes.
    public static func agentID(ofAncestorsOf pid: Int32 = getpid()) -> String? {
        let commands = Dictionary(runningProcesses().map { ($0.pid, $0.command) }, uniquingKeysWith: { a, _ in a })
        var current = pid
        for _ in 0..<12 {
            if let command = commands[current], case .agent(let agent)? = classify(command), agent != .claude {
                return "\(agent.rawValue):\(current)"
            }
            guard let parent = ClaudeSessions.parentPID(of: current), parent > 1 else { return nil }
            current = parent
        }
        return nil
    }

    nonisolated(unsafe) private static var processes: (list: [Process], at: Date) = ([], .distantPast)
    private static let processesLock = NSLock()

    /// The process list, one `ps` per pass: the session scan, the terminals and the
    /// headless check each asked for it, three `ps` every three seconds.
    static func runningProcesses() -> [Process] {
        if let recent = processesLock.withLock({ Date().timeIntervalSince(processes.at) < 1 ? processes.list : nil }) { return recent }
        let list: [Process] = run("/bin/ps", ["-axo", "pid=,pcpu=,command="]).split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = Int32(parts[0]), let cpu = Double(parts[1]) else { return nil }
            return Process(pid: pid, cpu: cpu, command: String(parts[2]))
        }
        processesLock.withLock { processes = (list, Date()) }
        return list
    }

    /// Each process's folder, asked of the kernel directly (an `lsof` per pass cost
    /// more than everything else the sidebar does).
    static func workingDirectories(of pids: [Int32]) -> [Int32: String] {
        var result: [Int32: String] = [:]
        for pid in pids {
            if let path = Kernel.workingDirectory(of: pid) { result[pid] = path }
        }
        return result
    }

    nonisolated(unsafe) private static var branches = [String: (name: String?, at: Date)]()
    private static let branchesLock = NSLock()

    /// A `git` per folder every three seconds added up: each branch is asked again only
    /// after half a minute.
    static func branch(of worktree: String) -> String? {
        if let known = branchesLock.withLock({ branches[worktree] }), Date().timeIntervalSince(known.at) < 30 { return known.name }
        let name = run("/usr/bin/git", ["-C", worktree, "branch", "--show-current"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        branchesLock.withLock { branches[worktree] = (name.isEmpty ? nil : name, Date()) }
        return name.isEmpty ? nil : name
    }

    /// Read only Orca's terminal identity from this process's environment. The
    /// argv section is skipped: a prompt mentioning a handle is not an identity.
    public static func terminalHandle(inProcessArguments data: Data) -> String? {
        Kernel.environment("ORCA_TERMINAL_HANDLE", inProcessArguments: data)
    }

    private static func terminalHandle(of pid: Int32) -> String? {
        Kernel.environment("ORCA_TERMINAL_HANDLE", of: pid)
    }

    static func run(_ path: String, _ arguments: [String]) -> String {
        // (As before, what it printed counts however it ended.)
        Command.output(path, arguments, anyEnd: true).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

/// One agent conversation you can send marks to: a Claude Code session (several
/// can share a worktree) or a Codex process.
public struct AgentTerminal: Identifiable, Equatable, Sendable {
    public enum State: String, Sendable { case waiting, working, shell, listening, idle }

    /// The Claude session id, or `codex:<pid>`.
    public var id: String
    public var agent: AgentSession.Agent
    public var pid: Int32
    /// The session's name ("PHOTO EDITOR"), or the folder when it has none.
    public var name: String
    public var named: Bool
    public var worktree: String
    public var branch: String?
    public var state: State
    public var lastMessage: String?
    public var pending: Int
    public var pendingComments: [String]
    /// Every pending mark's id, oldest first.
    public var pendingIDs: [String] = []
    /// Where those marks were made ("localhost:3001", "Orca"), once each.
    public var pendingPlaces: [String] = []
    public var updatedAt: Date?
    /// Crops of the marks still waiting, newest first (up to 4): the ring's queue.
    public var pendingImages: [String] = []
    /// Pending marks not yet typed into the terminal nor read by the agent.
    public var undelivered: Int = 0
    /// Exact Orca tab identity injected when the process starts (never guessed by folder).
    public var orcaHandle: String? = nil
    /// The conversation's log (Claude's transcript, Codex's rollout), when known.
    public var log: URL? = nil
    /// When you last sent it something (or it opened, if later). Nil: not known.
    public var lastSent: Date? = nil

    /// When it was last in use: you sent it something, or it wrote.
    public var lastUsed: Date { max(lastSent ?? .distantPast, updatedAt ?? .distantPast) }

    /// Of the sessions resting in "+N", the last used ones, enough for `minimum` in
    /// sight with the `shown` still awake: after a night the sidebar isn't empty.
    public static func keptInSight(resting: [(id: String, used: Date)], shown: Int, minimum: Int) -> Set<String> {
        let room = max(0, minimum - shown)
        return Set(resting.sorted { $0.used > $1.used }.prefix(room).map(\.id))
    }
}

extension AgentSessions {
    /// Every agent conversation open right now, busiest first within each folder.
    /// `keeping`: destinations kept even when they'd be left out (the one you chose).
    /// `recent`: marks made lately, sent or not (one is something you sent that session).
    public static func terminals(pending: [Annotation] = [], recent: [Annotation] = [], keeping: Set<String> = []) -> [AgentTerminal] {
        let all = runningProcesses()
        let processes = all.compactMap { p in classify(p.command).map { (p, $0) } }
        // Which sessions have an `aki wait` listening for them.
        let listening = Set(processes.compactMap { process, kind -> String? in
            kind == .wait ? ClaudeSessions.session(ofAncestorsOf: process.pid)?.sessionId : nil
        })
        var roots: [String: String] = [:]
        func root(_ cwd: String) -> String {
            if let known = roots[cwd] { return known }
            let found = Worktree.root(of: cwd)
            roots[cwd] = found
            return found
        }
        var branches: [String: String?] = [:]
        func branchOf(_ worktree: String) -> String? {
            if let known = branches[worktree] { return known }
            let found = branch(of: worktree)
            branches[worktree] = found
            return found
        }
        func marks(for id: String, worktree: String) -> [Annotation] {
            pending.filter { a in
                if let target = a["session_id"]?.string { return target == id }
                return a["worktree"]?.string == worktree
            }
        }
        func images(_ list: [Annotation]) -> [String] {
            list.sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }
                .compactMap { $0["image_path"]?.string }.prefix(4).map { $0 }
        }
        func unsent(_ list: [Annotation]) -> Int {
            list.filter { $0["delivered_at"]?.string == nil && $0["read_at"]?.string == nil }.count
        }
        func newest(_ list: [Annotation]) -> [Annotation] {
            Array(list.sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }.prefix(3))
        }
        func comments(_ list: [Annotation]) -> [String] {
            newest(list).map { $0["comment"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "(no text)" }
        }
        // Every pending mark's id, oldest first (the message to the agent names them all).
        // Where the marks were made ("localhost:3001", "Orca"), once each.
        func places(_ list: [Annotation]) -> [String] {
            var seen: [String] = []
            for a in list {
                let place: String? = a["url"]?.string.flatMap(URL.init(string:)).flatMap { u in
                    u.host().map { $0 + (u.port.map { ":\($0)" } ?? "") }
                } ?? a["app"]?.object?["name"]?.string
                if let place, !seen.contains(place) { seen.append(place) }
            }
            return seen
        }
        func ids(_ list: [Annotation]) -> [String] {
            list.sorted { ($0["created_at"]?.string ?? "") < ($1["created_at"]?.string ?? "") }.map(\.id)
        }

        // The last thing you sent each conversation (a prompt, or a mark made for it),
        // and when its process opened.
        let prompts = PromptHistory.lastSent(since: Date().addingTimeInterval(-6 * 3600))
        // Nil when its prompts can't be known (no id, no history kept): it rests the old way.
        // `prompts`: its id in the prompt history; `id`: the destination's (marks name it).
        func sent(_ conversation: String?, id: String, pid: Int32, worktree: String) -> Date? {
            guard let conversation else { return nil }
            let made = recent.filter { a in
                if let target = a["session_id"]?.string { return target == id }
                return a["worktree"]?.string == worktree
            }.map(MarkFolder.created)
            return ([prompts[conversation], PromptHistory.started(pid), PromptHistory.switched(pid, to: conversation)].compactMap { $0 } + made).max()
        }
        let codexKeepsHistory = PromptHistory.codexKeepsHistory()
        let claudeKeepsHistory = FileManager.default.fileExists(atPath: PromptHistory.claude.path)

        var result: [AgentTerminal] = []
        for session in ClaudeSessions.live() {
            let worktree = root(session.cwd)
            let mine = marks(for: session.sessionId, worktree: worktree)
            let state: AgentTerminal.State = switch session.status {
            case .waiting: .waiting
            case .busy: .working
            case .shell: .shell
            default: listening.contains(session.sessionId) ? .listening : .idle
            }
            let given = session.nameSource == "user" ? session.name : nil
            let title = given ?? ClaudeSessions.title(sessionId: session.sessionId, cwd: session.cwd)
            result.append(AgentTerminal(
                id: session.sessionId, agent: .claude, pid: session.pid,
                name: title ?? URL(filePath: worktree).lastPathComponent, named: title != nil,
                worktree: worktree, branch: branchOf(worktree), state: state,
                lastMessage: ClaudeSessions.lastAgentMessage(sessionId: session.sessionId, cwd: session.cwd),
                pending: mine.count, pendingComments: comments(mine), pendingIDs: ids(mine), pendingPlaces: places(mine), updatedAt: session.updatedAt,
                pendingImages: images(mine), undelivered: unsent(mine), orcaHandle: terminalHandle(of: session.pid),
                log: ClaudeSessions.transcript(sessionId: session.sessionId, cwd: session.cwd, projects: ClaudeSessions.projects),
                // The app's prompts aren't in Claude Code's history: not known.
                lastSent: session.desktop || !claudeKeepsHistory ? nil : sent(session.sessionId, id: session.sessionId, pid: session.pid, worktree: worktree)))
        }
        // The Claude app's Code sessions that wrote no registry entry: found by their
        // process (the app's own Claude Code, run as a program), the session's id in its
        // command (--resume=<id> or --session-id=<id>), its folder from the kernel.
        let registered = Set(result.map(\.pid))
        let appSessions = all.filter { process in
            !registered.contains(process.pid) && Self.isClaudeAppSession(process.command)
        }
        let appFolders = workingDirectories(of: appSessions.map(\.pid))
        for process in appSessions {
            // Without its id, its name and transcript are unknown: not offered as a destination.
            guard let cwd = appFolders[process.pid], cwd != "/", let id = Self.sessionID(in: process.command) else { continue }
            let worktree = root(cwd)
            let mine = marks(for: id, worktree: worktree)
            let title = ClaudeSessions.title(sessionId: id, cwd: cwd)
            result.append(AgentTerminal(
                id: id, agent: .claude, pid: process.pid,
                name: title ?? URL(filePath: worktree).lastPathComponent, named: title != nil,
                worktree: worktree, branch: branchOf(worktree), state: process.cpu >= 8 ? .working : .idle,
                lastMessage: ClaudeSessions.lastAgentMessage(sessionId: id, cwd: cwd),
                pending: mine.count, pendingComments: comments(mine), pendingIDs: ids(mine), pendingPlaces: places(mine), updatedAt: nil,
                pendingImages: images(mine), undelivered: unsent(mine), orcaHandle: nil,
                // The app's prompts aren't in Claude Code's history: not known.
                log: ClaudeSessions.transcript(sessionId: id, cwd: cwd, projects: ClaudeSessions.projects)))
        }
        // Other agents keep no registry: one entry per process, named after its folder.
        let others = processes.compactMap { process, kind -> (Process, AgentSession.Agent)? in
            if case .agent(let agent) = kind, agent != .claude { return (process, agent) }
            return nil
        }
        let cwds = workingDirectories(of: others.map(\.0.pid))
        // Any of its logs mid-turn (the conversation, or a subagent working for it).
        let codexLogs = CodexSessions.openLogs(of: others.filter { $0.1 == .codex }.map(\.0.pid))
        for (process, agent) in others {
            guard let cwd = cwds[process.pid], cwd != "/" else { continue }
            let worktree = root(cwd)
            let id = "\(agent.rawValue):\(process.pid)"
            // Codex names its conversations ("Revisar NFs no Drive"): that, else the folder.
            let log = agent == .codex ? CodexSessions.newest(codexLogs[process.pid] ?? []) : nil
            let thread = log.flatMap { CodexSessions.threadName(of: $0) }
            let mine = marks(for: id, worktree: worktree)
            // Last active: when its conversation was last written (as Claude's registry says).
            let written = log.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            result.append(AgentTerminal(
                id: id, agent: agent, pid: process.pid, name: thread ?? URL(filePath: worktree).lastPathComponent, named: thread != nil,
                worktree: worktree, branch: branchOf(worktree), state: process.cpu >= 8 || (codexLogs[process.pid] ?? []).contains(where: { CodexSessions.working(log: $0) }) ? .working : .idle,
                lastMessage: nil, pending: mine.count, pendingComments: comments(mine), pendingIDs: ids(mine), pendingPlaces: places(mine), updatedAt: written,
                pendingImages: images(mine), undelivered: unsent(mine), orcaHandle: terminalHandle(of: process.pid), log: log,
                lastSent: codexKeepsHistory ? sent(log.flatMap(CodexSessions.conversationID(of:)), id: id, pid: process.pid, worktree: worktree) : nil))
        }
        // The agents' own desktop apps: one destination each, the conversation open in it.
        for app in DesktopApps.running(in: all) {
            let id = DesktopApps.prefix + app.bundleID
            let worktree = String(app.path.dropLast(4))
            let mine = marks(for: id, worktree: worktree)
            let agent = DesktopApps.known[app.bundleID] ?? .codex
            let name = DesktopApps.conversationName(app)
            let working = (agent == .codex && DesktopApps.codexWorking(app: app.pid, processes: all)) || DesktopApps.answering(app, processes: all)
            result.append(AgentTerminal(
                id: id, agent: agent, pid: app.pid, name: name ?? app.name, named: true,
                worktree: worktree, branch: nil, state: working ? .working : .idle,
                lastMessage: nil, pending: mine.count, pendingComments: comments(mine), pendingIDs: ids(mine), pendingPlaces: places(mine),
                // Open is in use: never left to rest in "+N". To the ten minutes: a new
                // date each pass made the sidebar redraw every three seconds.
                updatedAt: Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 600).rounded(.down) * 600),
                pendingImages: images(mine), undelivered: unsent(mine), orcaHandle: nil))
            // The app's own recent conversations (Claude's chats, Codex's threads), each a
            // destination of its own: Aki opens it by the app's link, then pastes. The ones
            // left for five hours wait in "+N".
            // Older ones still wanted (marks waiting for them, or the one you chose).
            let wanted = Set((pending.compactMap { $0["session_id"]?.string } + keeping).compactMap { wantedID in
                DesktopApps.bundleID(of: wantedID) == app.bundleID ? DesktopApps.conversation(of: wantedID) : nil
            })
            var conversations = agent == .claude ? ClaudeAppUsage.conversations() : CodexAppThreads.recent()
            let missing = wanted.subtracting(conversations.map(\.id))
            if !missing.isEmpty {
                conversations += agent == .claude ? ClaudeAppUsage.known(ids: missing) : CodexAppThreads.threads(ids: missing)
            }
            // Two of the same name can't be told apart in the app (Aki checks the page by its
            // title): neither is offered. Codex's names are all counted, not just the recent.
            var names: [String: Int] = [:]
            for conversation in conversations { names[conversation.name, default: 0] += 1 }
            if agent == .codex {
                let shown = Set(conversations.map(\.id))
                for other in CodexAppThreads.allNames(except: shown) { names[other, default: 0] += 1 }
            }
            for (index, conversation) in conversations.enumerated() where names[conversation.name] == 1 {
                let chatID = id + "#" + conversation.id
                let theirs = pending.filter { $0["session_id"]?.string == chatID }
                guard index < DesktopApps.conversationsShown || wanted.contains(conversation.id) else { continue }
                let answering = conversation.log.map { CodexSessions.working(log: $0) } ?? false
                result.append(AgentTerminal(
                    id: chatID, agent: agent, pid: app.pid, name: conversation.name, named: true,
                    worktree: worktree, branch: nil, state: answering ? .working : .idle,
                    lastMessage: nil, pending: theirs.count, pendingComments: comments(theirs), pendingIDs: ids(theirs), pendingPlaces: places(theirs),
                    updatedAt: conversation.updated,
                    pendingImages: images(theirs), undelivered: unsent(theirs), orcaHandle: nil))
            }
        }
        // The same Claude conversation open in two tabs (resumed twice) is one
        // destination: the one that moved last.
        var unique: [AgentTerminal] = []
        var at: [String: Int] = [:]
        for terminal in result {
            if let i = at[terminal.id] {
                if (terminal.updatedAt ?? .distantPast) > (unique[i].updatedAt ?? .distantPast) { unique[i] = terminal }
            } else {
                at[terminal.id] = unique.count
                unique.append(terminal)
            }
        }
        return unique.sorted { a, b in
            if a.worktree != b.worktree { return a.worktree.localizedStandardCompare(b.worktree) == .orderedAscending }
            return (a.updatedAt ?? .distantPast) > (b.updatedAt ?? .distantPast)
        }
    }
}


/// A tab's title without the status sign Claude Code puts in front (✳ ✶ ✻ ✽ ✢ ·,
/// ◐◓◑◒, a braille spinner) and the space after it; anything else stays ("🐛 Login").
public func tabNameWithoutStatus(_ title: String) -> String {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = trimmed.unicodeScalars.first,
          "✳✶✻✽✢·◐◓◑◒".unicodeScalars.contains(first) || (0x2800...0x28FF).contains(first.value),
          trimmed.unicodeScalars.dropFirst().first == " "
    else { return trimmed }
    return String(String.UnicodeScalarView(trimmed.unicodeScalars.dropFirst())).trimmingCharacters(in: .whitespaces)
}

extension AgentSessions {
    /// Of the agents' processes `pids`, the one that started `pid` (the agent that ran
    /// the dev server: its nearest ancestor among them).
    public static func starter(of pid: Int32, among pids: Set<Int32>) -> Int32? {
        var current = pid
        for _ in 0..<16 {
            if pids.contains(current) { return current }
            guard let parent = ClaudeSessions.parentPID(of: current), parent > 1 else { return nil }
            current = parent
        }
        return nil
    }

    /// Whether the end of a conversation's log names a local port ("localhost:5173",
    /// "127.0.0.1:5173"): the agent is working on that page.
    public static func mentions(port: Int, log: URL, bytes: UInt64 = 256 * 1024) -> Bool {
        let (text, _) = CodexSessions.tail(of: log, bytes: bytes)
        return text.range(of: "(localhost|127\\.0\\.0\\.1|0\\.0\\.0\\.0|\\[::1\\]):\(port)(?![0-9])", options: .regularExpression) != nil
    }
}

extension AgentTerminal {
    /// A session about to be opened from the marking card ("+ New"): no process yet,
    /// only where it will run and which agent.
    public static func opening(id: String, agent: AgentSession.Agent, name: String, worktree: String) -> AgentTerminal {
        AgentTerminal(id: id, agent: agent, pid: 0, name: name, named: true, worktree: worktree, branch: nil,
                      state: .idle, lastMessage: nil, pending: 0, pendingComments: [], updatedAt: nil)
    }
}

extension AgentSession.Agent {
    /// The agent's name as people know it.
    public var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .grok: "Grok CLI"
        case .opencode: "opencode"
        case .cursor: "Cursor Agent"
        }
    }
}

extension AgentTerminal {
    /// The app it runs in, when the core knows it (an Orca tab); a system's shell may know more.
    public var hostApp: String? { orcaHandle != nil ? "Orca" : nil }
}

extension AgentTerminal {
    /// A made-up session (tests, and `aki sidebar`'s fixture mode for screenshots).
    public static func sample(id: String, agent: AgentSession.Agent = .claude, name: String, worktree: String,
                              branch: String? = nil, state: State = .idle, lastMessage: String? = nil,
                              pendingComments: [String] = [], undelivered: Int = 0, updatedAt: Date? = nil,
                              inOrca: Bool = true) -> AgentTerminal {
        AgentTerminal(
            id: id, agent: agent, pid: 0, name: name, named: true, worktree: worktree, branch: branch, state: state,
            lastMessage: lastMessage, pending: pendingComments.count, pendingComments: pendingComments,
            pendingIDs: pendingComments.indices.map { "aki_sample_\(id)_\($0)" }, updatedAt: updatedAt,
            undelivered: undelivered, orcaHandle: inOrca ? "sample" : nil)
    }
}
