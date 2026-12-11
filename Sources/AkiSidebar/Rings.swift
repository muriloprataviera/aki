import AkiCore
import Foundation

/// One ring: an agent (Claude, Codex) and the terminals it has open.
public struct AgentGroup: Identifiable, Equatable, Sendable {
    public let agent: AgentSession.Agent
    /// Terminals shown in the sidebar (the ring's state comes from these).
    public var sessions: [AgentSession]
    /// Terminals the user hid; listed in the card only on request.
    public var hidden: [AgentSession] = []

    public init(agent: AgentSession.Agent, sessions: [AgentSession], hidden: [AgentSession] = []) {
        self.agent = agent
        self.sessions = sessions
        self.hidden = hidden
    }

    public var id: String { agent.rawValue }
    public var pending: Int { sessions.reduce(0) { $0 + $1.pending } }
    public var working: Bool { sessions.contains(where: \.working) }
    public var listening: Bool { sessions.contains(where: \.listening) }
}

/// What one ring in the sidebar stands for.
public enum Ring: Identifiable, Equatable, Sendable {
    case agent(AgentGroup)
    case terminal(AgentTerminal)
    /// Terminals past the limit, folded into one "+N" ring.
    case more([AgentTerminal])
    /// Sessions you hid, in one small ring at the end, to bring them back.
    case hidden([AgentTerminal])
    /// How much of an AI account's weekly limit is used (Claude, Codex), at the end.
    case usage(UsageLimits)
    /// Aki is looking for your open sessions (starting up, after Connect).
    case searching

    public var id: String {
        switch self {
        case .agent(let group): "agent:" + group.id
        case .terminal(let terminal): "terminal:" + terminal.id
        case .more: "more"
        case .hidden: "hidden"
        case .usage(let limits): "usage:" + limits.agent.rawValue
        case .searching: "searching"
        }
    }

    public var pending: Int {
        switch self {
        case .agent(let group): group.pending
        case .terminal(let terminal): terminal.pending
        case .more(let sessions): sessions.reduce(0) { $0 + $1.pending }
        case .hidden, .usage, .searching: 0
        }
    }
}

/// Which sessions get a ring, in what order, and which wait in "+N": worked out the
/// same way on every system from the sessions open and the settings.
public struct RingSelection: Sendable {
    /// The settings the rings depend on.
    public struct Settings: Equatable, Sendable {
        public var hiddenTerminals: Set<String> = []
        public var hiddenWorktrees: Set<String> = []
        public var untrackedAgents: Set<String> = []
        public var tracksClaude = true
        public var tracksCodex = true
        public var showProjects = true
        public var ringOrder: [String] = []
        public var maxTerminals = 10
        public var minTerminals = 3
        public var mode: RingMode = .terminals

        public init() {}

        public func tracks(_ agent: AgentSession.Agent) -> Bool {
            switch agent {
            case .claude: tracksClaude
            case .codex: tracksCodex
            default: !untrackedAgents.contains(agent.rawValue)
            }
        }
    }

    public let terminals: [AgentTerminal]
    public let settings: Settings
    /// The destination: the session marks go to.
    public let selected: String?
    public let now: Date
    /// Sessions whose app was switched off in Settings (Terminals), by id.
    public let disconnected: Set<String>

    /// Conversations of tracked agents that aren't hidden nor resting, in sidebar order.
    public private(set) var visible: [AgentTerminal] = []
    /// Resting sessions kept in sight anyway ("Show at least").
    public private(set) var kept: Set<String> = []
    /// The session rings (terminals mode): one each, then "+N" when some don't fit.
    public private(set) var sessionRings: [Ring] = []
    /// Session ids in ring order (1, 2, 3…), then those waiting in "+N".
    public private(set) var numbered: [String] = []

    public init(terminals: [AgentTerminal], settings: Settings, selected: String?, now: Date = Date(),
                disconnected: Set<String> = []) {
        self.terminals = terminals
        self.settings = settings
        self.selected = selected
        self.now = now
        self.disconnected = disconnected
        kept = workOutKept()
        visible = workOutVisible()
        sessionRings = workOutRings()
        let shown = sessionRings.compactMap { ring -> String? in
            if case .terminal(let t) = ring { return t.id }
            return nil
        }
        numbered = shown + visible.map(\.id).filter { !shown.contains($0) }
    }

    /// Off in Settings: its agent untracked, its project switched off (Claude / Codex)
    /// or its terminal app disconnected (Terminals).
    public func switchedOff(_ terminal: AgentTerminal) -> Bool {
        settings.hiddenWorktrees.contains(terminal.worktree) || !settings.tracks(terminal.agent)
            || disconnected.contains(terminal.id)
    }

    /// Nothing sent to it for five hours (no prompt, no mark made for it): it waits in
    /// "+N", the destination too and even if it's still working (a loop that runs
    /// alone doesn't keep it out), and comes back as soon as you send it something.
    /// Without a prompt history (an app's chat): untouched for five hours, nothing
    /// for it, not working and not the destination.
    public func resting(_ t: AgentTerminal) -> Bool {
        if let sent = t.lastSent {
            // Done with a long job and asking you something since: back in sight.
            // (Until that question is five hours old too.)
            if t.state == .waiting, let updated = t.updatedAt, updated > sent,
                now.timeIntervalSince(updated) <= 5 * 3600 { return false }
            return now.timeIntervalSince(sent) > 5 * 3600
        }
        guard t.pending == 0, t.id != selected,
            let updated = t.updatedAt, now.timeIntervalSince(updated) > 5 * 3600
        else { return false }
        return t.state != .working
    }

    /// Resting and not one of the last used kept in sight (Settings → "Show at least").
    public func asleep(_ t: AgentTerminal) -> Bool {
        resting(t) && !kept.contains(t.id)
    }

    /// Every session you can mark for: the sidebar's, then the ones hidden from it.
    /// In the rings' numbering, so ⌘1 is the ring numbered 1.
    public var markable: [AgentTerminal] {
        let order = numbered
        let shown = visible.sorted { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
        return shown + terminals.filter { (settings.hiddenTerminals.contains($0.id) || asleep($0)) && !switchedOff($0) }
    }

    /// A session's number (1, 2, 3…): its place in sidebar order.
    public func number(of id: String) -> Int? {
        numbered.firstIndex(of: id).map { $0 + 1 }
    }

    private func workOutKept() -> Set<String> {
        let open = terminals.filter { !settings.hiddenTerminals.contains($0.id) && !switchedOff($0) }
        // Never past "Show at most": those would fold back into "+N".
        let sleeping = open.filter { resting($0) }
        return AgentTerminal.keptInSight(resting: sleeping.map { ($0.id, $0.lastUsed) }, shown: open.count - sleeping.count,
                                         minimum: min(settings.minTerminals, max(2, settings.maxTerminals)))
    }

    private func workOutVisible() -> [AgentTerminal] {
        let shown = terminals.filter { !settings.hiddenTerminals.contains($0.id) && !switchedOff($0) && !asleep($0) }
        // Your dragged order first; sessions you never moved keep their place after.
        let rank = Dictionary(settings.ringOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let ordered = shown.enumerated().sorted { a, b in
            switch (rank[a.element.id], rank[b.element.id]) {
            case let (x?, y?): x < y
            case (_?, nil): true
            case (nil, _?): false
            default: a.offset < b.offset
            }
        }.map(\.element)
        // Sessions of one project side by side (its first session sets its place).
        guard settings.showProjects else { return ordered }
        var projects: [String] = []
        for t in ordered where !projects.contains(SidebarProjects.key(of: t)) { projects.append(SidebarProjects.key(of: t)) }
        return projects.flatMap { key in ordered.filter { SidebarProjects.key(of: $0) == key } }
    }

    private func workOutRings() -> [Ring] {
        guard settings.mode == .terminals else { return [] }
        // Hidden sessions live in the "+N" ring, with the ones past the limit.
        let hidden = terminals.filter {
            (settings.hiddenTerminals.contains($0.id) || (asleep($0) && !switchedOff($0))) && settings.tracks($0.agent)
        }
        let all = visible
        let limit = max(2, settings.maxTerminals)
        guard all.count > limit else { return all.map(Ring.terminal) + (hidden.isEmpty ? [] : [.more(hidden)]) }
        // The ones that need you or are busy get a ring (and the destination
        // always does); shown in their usual order so rings don't jump around.
        func activity(_ t: AgentTerminal) -> Int {
            var score = t.id == selected ? 32 : 0
            if t.state == .waiting { score += 16 }
            if t.pending > 0 { score += 8 }
            if t.state == .working || t.state == .shell { score += 4 }
            if t.state == .listening { score += 2 }
            return score
        }
        let ranked = all.enumerated().sorted { a, b in
            activity(a.element) != activity(b.element) ? activity(a.element) > activity(b.element) : a.offset < b.offset
        }
        // Every project shows (its name over it): first the destination and each
        // project's most active session, then the rest of the room by activity.
        var keep: [String] = []
        if let destination = selected, all.contains(where: { $0.id == destination }) { keep.append(destination) }
        if settings.showProjects {
            var seen = Set(keep.compactMap { id in all.first { $0.id == id }.map(SidebarProjects.key(of:)) })
            for entry in ranked where keep.count < limit - 1 {
                let key = SidebarProjects.key(of: entry.element)
                if seen.insert(key).inserted, !keep.contains(entry.element.id) { keep.append(entry.element.id) }
            }
        }
        for entry in ranked where keep.count < limit - 1 && !keep.contains(entry.element.id) { keep.append(entry.element.id) }
        let keepSet = Set(keep)
        return all.filter { keepSet.contains($0.id) }.map(Ring.terminal) + [.more(all.filter { !keepSet.contains($0.id) } + hidden)]
    }
}

/// Projects: the sessions of one folder side by side, with a name over them.
public enum SidebarProjects {
    /// The project a session belongs to: the closest numbered folder it lives under
    /// ("08_ACME_LEGACY" for a worktree deep inside it), else its own folder.
    public static func key(of terminal: AgentTerminal) -> String { key(ofWorktree: terminal.worktree) }

    public static func key(ofWorktree worktree: String) -> String {
        let parts = URL(filePath: worktree).pathComponents
        // The innermost one: "04_PROJETOS" above everything isn't a project.
        return parts.last { $0.range(of: #"^\d+_"#, options: .regularExpression) != nil } ?? parts.last ?? ""
    }

    private static func words(_ k: String) -> [String] {
        k.replacingOccurrences(of: #"^\d+[_\-. ]+"#, with: "", options: .regularExpression)
            .split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " }).map(String.init)
    }

    /// A project's short name over its group of rings: the one you gave it, else no
    /// number and without a first word every project shares ("ACME_LEGACY" → "LEGACY").
    /// `worktree`: one of its sessions' folders, to look at its siblings.
    public static func label(_ key: String, given: [String: String], worktree: String?) -> String {
        if let name = given[key], !name.isEmpty { return name.uppercased() }
        return autoLabel(key, worktree: worktree)
    }

    /// The name a project gets by itself (see `label`).
    public static func autoLabel(_ key: String, worktree: String?) -> String {
        var w = words(key)
        // A first word its sibling folders share ("ACME_" in 08_ACME_LEGACY,
        // 09_ACME_PAYMENTS…) says nothing: it goes.
        if w.count > 1, let worktree {
            var folder = URL(filePath: worktree)
            while folder.lastPathComponent != key, folder.pathComponents.count > 1 { folder.deleteLastPathComponent() }
            let siblings = (try? FileManager.default.contentsOfDirectory(atPath: folder.deletingLastPathComponent().path)) ?? []
            if siblings.filter({ words($0).first == w[0] }).count > 1 { w.removeFirst() }
        }
        return (w.first ?? key).uppercased()
    }

    /// Runs of session rings from one project, in ring order (indices into `rings`).
    public static func runs(_ rings: [Ring]) -> [(key: String, indices: [Int])] {
        var runs: [(key: String, indices: [Int])] = []
        for (i, ring) in rings.enumerated() {
            guard case .terminal(let t) = ring else { continue }
            let key = key(of: t)
            if let last = runs.last, last.key == key, last.indices.last == i - 1 {
                runs[runs.count - 1].indices.append(i)
            } else {
                runs.append((key, [i]))
            }
        }
        return runs
    }

    /// Where each project's name goes along the bar, and how wide it may be: over its
    /// group, pushed apart from its neighbours when they'd touch, and cut short only
    /// when the bar has no room at all (the Mac's nameSpots).
    public static func spots(_ groups: [(first: Int, last: Int, label: String)], layout: SidebarLayout)
        -> [(center: CGFloat, width: CGFloat)]
    {
        let gap = 6 * layout.scale
        // The capsule's width: dot + letters (heavy, 11 pt, tracked) + padding.
        func natural(_ label: String) -> CGFloat { (CGFloat(label.count) * 8.2 + 34) * layout.scale }
        var spots = groups.map { g -> (center: CGFloat, width: CGFloat) in
            ((layout.cellAlongCenter(g.first) + layout.cellAlongCenter(g.last)) / 2, natural(g.label))
        }
        let eyeLimit = layout.cellAlongCenter(0) - 28 * layout.scale + gap
        // The first name starts after the projects eye…
        if let first = spots.first, first.center < eyeLimit + first.width / 2 { spots[0].center = eyeLimit + first.width / 2 }
        // …push right where two would overlap…
        for i in spots.indices.dropFirst() {
            let minCenter = spots[i - 1].center + spots[i - 1].width / 2 + gap + spots[i].width / 2
            if spots[i].center < minCenter { spots[i].center = minCenter }
        }
        guard let lastGroup = groups.last else { return spots }
        // …then back left from the bar's end, shrinking only if they still don't fit.
        let end = layout.cellAlongCenter(lastGroup.last) + layout.step / 2 + 30 * layout.scale
        for i in spots.indices.reversed() {
            let maxCenter = (i == spots.count - 1 ? end : spots[i + 1].center - spots[i + 1].width / 2 - gap) - spots[i].width / 2
            if spots[i].center > maxCenter { spots[i].center = maxCenter }
        }
        for i in spots.indices.dropFirst() {
            let room = (spots[i].center - spots[i].width / 2) - (spots[i - 1].center + spots[i - 1].width / 2) - gap
            if room < 0 {
                spots[i - 1].width += room
                spots[i].width += room
                spots[i - 1].center += room / 2
                spots[i].center -= room / 2
            }
        }
        // Squeezed back over the eye: they all narrow alike (never under the capsule's own
        // minimum) and line up from the eye on.
        if let first = spots.first, first.center - first.width / 2 < eyeLimit {
            let minWidth = 30 * layout.scale
            let room = max(end - eyeLimit - gap * CGFloat(spots.count - 1), 0)
            var atMin = Set<Int>()
            var factor: CGFloat = 1
            for _ in spots.indices {
                let free = spots.indices.filter { !atMin.contains($0) }.reduce(0) { $0 + spots[$1].width }
                factor = min(1, max(room - CGFloat(atMin.count) * minWidth, 0) / max(free, 1))
                let more = Set(spots.indices.filter { !atMin.contains($0) && spots[$0].width * factor < minWidth })
                if more.isEmpty { break }
                atMin.formUnion(more)
            }
            var x = eyeLimit
            for i in spots.indices {
                spots[i].width = atMin.contains(i) ? minWidth : spots[i].width * factor
                spots[i].center = x + spots[i].width / 2
                x += spots[i].width + gap
            }
        }
        return spots
    }
}
